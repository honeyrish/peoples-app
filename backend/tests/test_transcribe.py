import io
from types import SimpleNamespace

import pytest

from app import create_app
from app.config import Config
from app.services.assistant import FakeAssistant
from app.services.claude import AIServiceError
from app.services.extractor import FakeExtractor
from app.services.transcriber import FakeTranscriber, GroqTranscriber


def make(transcriber, **config):
    app = create_app(Config(**config), extractor=FakeExtractor({}),
                     assistant=FakeAssistant({"answer": "", "facts": [], "suggestions": []}),
                     transcriber=transcriber)
    app.testing = True
    return app.test_client()


def post(client, data=b"RIFF....fake audio", name="note.m4a", **form):
    return client.post("/api/transcribe", content_type="multipart/form-data",
                       data={"audio": (io.BytesIO(data), name), **form})


def test_transcribes_and_passes_language():
    fake = FakeTranscriber("Met Rahul today. He is learning Kotlin.")
    res = post(make(fake), language="EN")
    assert res.status_code == 200
    assert res.get_json() == {"text": "Met Rahul today. He is learning Kotlin."}
    assert fake.calls == [(18, "note.m4a", "en")]


@pytest.mark.parametrize("kwargs,status", [
    (dict(name="note.exe"), 415),
    (dict(name="noextension"), 415),
    (dict(data=b""), 400),
    (dict(language="english"), 400),
])
def test_rejects_bad_uploads(kwargs, status):
    fake = FakeTranscriber()
    assert post(make(fake), **kwargs).status_code == status
    assert fake.calls == []


def test_missing_file_field():
    res = make(FakeTranscriber()).post("/api/transcribe", data={"x": "y"})
    assert res.status_code == 400


def test_audio_size_limit():
    big = b"0" * (1024 * 1024 + 10)
    res = post(make(FakeTranscriber(), max_audio_mb=1), data=big)
    assert res.status_code == 413


def test_text_endpoints_keep_small_body_limit():
    client = make(FakeTranscriber())
    res = client.post("/api/ask", data=b"x" * (800 * 1024), content_type="application/json")
    assert res.status_code == 413


def test_transcription_errors_and_auth_and_rate_limit():
    client = make(FakeTranscriber(AIServiceError("Voice notes are not set up.", 503)))
    assert post(client).status_code == 503
    client = make(FakeTranscriber(), app_client_token="t" * 30)
    assert post(client).status_code == 401
    client = make(FakeTranscriber(), rate_limit_per_minute=1)
    assert post(client).status_code == 200
    assert post(client).status_code == 429


def test_groq_transcriber_without_key_is_a_clear_503(monkeypatch):
    monkeypatch.delenv("GROQ_API_KEY", raising=False)
    with pytest.raises(AIServiceError) as e:
        GroqTranscriber("whisper-large-v3-turbo").transcribe(b"x", "note.m4a", None)
    assert e.value.status == 503 and "GROQ_API_KEY" in str(e.value)


def test_groq_transcriber_calls_sdk_and_normalises_text():
    seen = {}

    def create(**kw):
        seen.update(kw)
        return SimpleNamespace(text="  hello \n world  ")

    client = SimpleNamespace(audio=SimpleNamespace(transcriptions=SimpleNamespace(create=create)))
    text = GroqTranscriber("whisper-large-v3-turbo", client=client).transcribe(b"abc", "note.m4a", "en")
    assert text == "hello world"
    assert seen["model"] == "whisper-large-v3-turbo"
    assert seen["file"] == ("note.m4a", b"abc")
    assert seen["language"] == "en"


def test_hint_is_normalised_and_capped():
    fake = FakeTranscriber()
    assert post(make(fake), hint="Rahul  Sharma,\nPriya " + "x" * 600).status_code == 200
    assert fake.hints[0].startswith("Rahul Sharma, Priya x")
    assert len(fake.hints[0]) == 500
    post(make(fake2 := FakeTranscriber()))
    assert fake2.hints == [None]


@pytest.mark.parametrize("text,expected", [
    ("Thank you.", ""),
    ("Outro Music", ""),
    ("[Music]", ""),
    ("Thanks for watching!", ""),
    ("Thank you for the notes, Priya.", "Thank you for the notes, Priya."),
    ("Met Rahul today.", "Met Rahul today."),
])
def test_silence_hallucinations_are_dropped(text, expected):
    from app.services.transcriber import strip_hallucination
    assert strip_hallucination(text) == expected


def test_echoed_hint_is_dropped():
    from app.services.transcriber import strip_hallucination
    hint = "Rahul Sharma, Priya Nair, Ashamed Rao"
    assert strip_hallucination("Rahul Sharma.", hint) == ""
    assert strip_hallucination("Priya Nair", hint) == ""
    # Real sentences that mention a name are kept.
    assert strip_hallucination("Called Rahul Sharma about the job.", hint) == \
        "Called Rahul Sharma about the job."
