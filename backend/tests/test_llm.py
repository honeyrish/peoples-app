import json
from types import SimpleNamespace

import groq
import httpx
import pytest

from app.config import Config
from app.services.claude import AIServiceError
from app.services.llm import ClaudeLLM, GroqLLM, make_llm


class _FakeCompletions:
    def __init__(self, result):
        self.result = result
        self.kwargs = None

    def create(self, **kwargs):
        self.kwargs = kwargs
        if isinstance(self.result, Exception):
            raise self.result
        return self.result


def _groq_client(result):
    completions = _FakeCompletions(result)
    return SimpleNamespace(chat=SimpleNamespace(completions=completions)), completions


def _completion(content, finish_reason="stop"):
    return SimpleNamespace(choices=[SimpleNamespace(
        finish_reason=finish_reason, message=SimpleNamespace(content=content))])


SCHEMA = {"type": "object", "properties": {}, "required": [], "additionalProperties": False}


def call(llm, effort="low"):
    return llm.generate_json(system="sys", user="usr", schema=SCHEMA,
                             schema_name="thing", effort=effort)


def test_groq_sends_strict_schema_and_parses_json():
    client, completions = _groq_client(_completion(json.dumps({"ok": True})))
    assert call(GroqLLM("openai/gpt-oss-120b", client=client)) == {"ok": True}
    kw = completions.kwargs
    assert kw["model"] == "openai/gpt-oss-120b"
    assert kw["messages"] == [{"role": "system", "content": "sys"},
                              {"role": "user", "content": "usr"}]
    assert kw["response_format"] == {
        "type": "json_schema",
        "json_schema": {"name": "thing", "strict": True, "schema": SCHEMA},
    }
    assert kw["reasoning_effort"] == "low"


@pytest.mark.parametrize("content,finish,status", [
    ("not json", "stop", 502),
    ("[1, 2]", "stop", 502),
    ('{"a":', "length", 422),
])
def test_groq_bad_output(content, finish, status):
    client, _ = _groq_client(_completion(content, finish))
    with pytest.raises(AIServiceError) as e:
        call(GroqLLM("m", client=client))
    assert e.value.status == status


def _status_error(cls, code):
    req = httpx.Request("POST", "https://api.groq.com/openai/v1/chat/completions")
    return cls("boom", response=httpx.Response(code, request=req), body=None)


@pytest.mark.parametrize("exc,status,text", [
    (_status_error(groq.AuthenticationError, 401), 503, "GROQ_API_KEY"),
    (_status_error(groq.RateLimitError, 429), 503, "rate limit"),
    (_status_error(groq.BadRequestError, 400), 502, "rejected"),
    (_status_error(groq.InternalServerError, 500), 502, "AI service error"),
])
def test_groq_errors_are_mapped(exc, status, text):
    client, _ = _groq_client(exc)
    with pytest.raises(AIServiceError) as e:
        call(GroqLLM("m", client=client))
    assert e.value.status == status and text in str(e.value)


def test_groq_without_key_is_a_clear_503(monkeypatch):
    monkeypatch.delenv("GROQ_API_KEY", raising=False)
    llm = GroqLLM("m")  # constructing must not fail; the app has to start
    with pytest.raises(AIServiceError) as e:
        call(llm)
    assert e.value.status == 503 and "GROQ_API_KEY" in str(e.value)


def test_provider_selection(monkeypatch):
    monkeypatch.setenv("AI_PROVIDER", "Groq")
    monkeypatch.setenv("GROQ_MODEL", "qwen/qwen3.8-27b")
    cfg = Config.from_env()
    llm = make_llm(cfg, client=object())
    assert isinstance(llm, GroqLLM) and llm.model == "qwen/qwen3.8-27b"

    monkeypatch.setenv("AI_PROVIDER", "anthropic")
    assert isinstance(make_llm(Config.from_env(), client=object()), ClaudeLLM)

    monkeypatch.setenv("AI_PROVIDER", "openai")
    with pytest.raises(ValueError):
        Config.from_env()


def test_extraction_prompt_spells_out_the_calendar():
    from app.schemas import ExtractRequest
    from app.services.extractor import build_user_message

    msg = build_user_message(ExtractRequest(note="x", reference_date="2026-11-27"))
    assert "Reference date (when the conversation happened): 2026-11-27 (Friday)" in msg
    assert "This week: Mon 2026-11-23" in msg
    assert "Next week: Mon 2026-11-30, Tue 2026-12-01, Wed 2026-12-02, Thu 2026-12-03, " \
           "Fri 2026-12-04, Sat 2026-12-05, Sun 2026-12-06" in msg
