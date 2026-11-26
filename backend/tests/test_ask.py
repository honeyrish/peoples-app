from types import SimpleNamespace

import pytest

from app.schemas import AskRequest
from app.services.assistant import build_user_message
from app.services.claude import AIServiceError, call_structured

RECORDS = [
    {"ref": "p1", "kind": "person", "person": "Rahul Sharma",
     "text": "Friend. Last contacted 2026-11-01.", "date": "2026-11-01"},
    {"ref": "m4", "kind": "memory", "person": "Rahul Sharma", "text": "Learning Kotlin"},
    {"ref": "c2", "kind": "promise", "person": "Priya", "text": "Send DBMS notes (pending)",
     "date": "2026-11-27"},
]


def ask_body(**overrides):
    body = {"question": "Who is learning Kotlin?", "today": "2026-11-26", "records": RECORDS}
    body.update(overrides)
    return body


def test_ask_keeps_only_grounded_facts(make_client):
    client, _ = make_client(answer={
        "answer": "  Rahul   is learning Kotlin. ",
        "facts": [
            {"text": "Rahul Sharma is learning Kotlin", "refs": ["m4", "p1", "m4"]},
            {"text": "Rahul also knows Swift", "refs": ["m99"]},      # cites nothing real
            {"text": "Uncited claim", "refs": []},
        ],
        "suggestions": ["Share a Kotlin resource with Rahul", "", "a", "b", "c"],
    })
    res = client.post("/api/ask", json=ask_body())
    assert res.status_code == 200
    data = res.get_json()
    assert data["answer"] == "Rahul is learning Kotlin."
    assert data["facts"] == [{"text": "Rahul Sharma is learning Kotlin", "refs": ["m4", "p1"]}]
    assert data["grounded"] is True
    assert len(data["suggestions"]) == 3
    assert data["warnings"] == ["Ignored 2 statement(s) not backed by your records."]
    assert client.assistant.calls[0].question == "Who is learning Kotlin?"


def test_ask_with_no_supported_facts_is_not_grounded(make_client):
    client, _ = make_client(answer={"answer": "", "facts": [], "suggestions": []})
    data = client.post("/api/ask", json=ask_body(question="Who has an interview?")).get_json()
    assert data["grounded"] is False
    assert data["facts"] == []
    assert "couldn't find" in data["answer"]


@pytest.mark.parametrize("body", [
    ask_body(question=""),
    ask_body(question="   "),
    ask_body(today="soon"),
    ask_body(records=[{**RECORDS[0], "ref": "x1"}]),          # bad ref format
    ask_body(records=[RECORDS[0], {**RECORDS[1], "ref": "p1"}]),  # duplicate refs
    ask_body(records=[{**RECORDS[0], "text": ""}]),
])
def test_ask_rejects_bad_requests(make_client, body):
    client, _ = make_client()
    assert client.post("/api/ask", json=body).status_code == 400
    assert client.assistant.calls == []


def test_ask_requires_token_when_configured(make_client):
    client, _ = make_client(token="s3cret")
    assert client.post("/api/ask", json=ask_body()).status_code == 401


def test_ask_surfaces_ai_errors(make_client):
    client, _ = make_client(answer=AIServiceError("AI service is busy.", 503))
    res = client.post("/api/ask", json=ask_body())
    assert res.status_code == 503 and res.get_json()["error"] == "AI service is busy."


def test_user_message_lists_records_and_question():
    msg = build_user_message(AskRequest.model_validate(ask_body()))
    assert "Today: 2026-11-26 (Thursday)" in msg
    assert "Tomorrow: 2026-11-27" in msg
    # Calendar weeks run Monday to Sunday.
    assert "This week: 2026-11-23 (Mon) to 2026-11-29 (Sun)" in msg
    assert "Next week: 2026-11-30 (Mon) to 2026-12-06 (Sun)" in msg
    assert "Last week: 2026-11-16 (Mon) to 2026-11-22 (Sun)" in msg
    assert "[m4] (memory; person: Rahul Sharma) Learning Kotlin" in msg
    assert "[c2] (promise; person: Priya; date: 2026-11-27) Send DBMS notes (pending)" in msg
    assert msg.endswith("Question: Who is learning Kotlin?")


class _RaisingMessages:
    def __init__(self, exc):
        self.exc = exc

    def create(self, **_):
        raise self.exc


def _client_raising(exc):
    return SimpleNamespace(beta=SimpleNamespace(messages=_RaisingMessages(exc)))


def test_missing_credentials_become_a_clear_503():
    with pytest.raises(AIServiceError) as e:
        call_structured(_client_raising(TypeError("Could not resolve authentication method")),
                        model="m", system="s", user="u", schema={}, effort="low")
    assert e.value.status == 503
    assert "no API key" in str(e.value)


def _client_returning(text, stop_reason="end_turn"):
    response = SimpleNamespace(stop_reason=stop_reason,
                               content=[SimpleNamespace(type="text", text=text)])
    return SimpleNamespace(beta=SimpleNamespace(
        messages=SimpleNamespace(create=lambda **_: response)))


def test_call_structured_parses_json_and_handles_bad_output():
    ok = call_structured(_client_returning('{"a": 1}'), model="m", system="s", user="u",
                         schema={}, effort="low")
    assert ok == {"a": 1}
    for text, stop in [("not json", "end_turn"), ("[1]", "end_turn"), ("{}", "refusal")]:
        with pytest.raises(AIServiceError):
            call_structured(_client_returning(text, stop), model="m", system="s", user="u",
                            schema={}, effort="low")
