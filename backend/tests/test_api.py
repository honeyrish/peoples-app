from datetime import date

from app.schemas import KnownPerson, RawExtraction
from app.services.extractor import ExtractionError, build_user_message
from app.schemas import ExtractRequest
from app.services.validation import match_person, validate_extraction

NOTE = (
    "I met Rahul today. He is learning Kotlin and preparing for a hackathon next month. "
    "I promised to send him Android resources tomorrow."
)


def payload(**overrides):
    body = {"note": NOTE, "reference_date": "2026-11-26",
            "known_people": [{"id": 7, "name": "Rahul Sharma"}, {"id": 8, "name": "Priya"}]}
    body.update(overrides)
    return body


def test_health(make_client):
    client, _ = make_client()
    assert client.get("/api/health").get_json() == {"status": "ok"}


def test_extract_happy_path(make_client):
    client, fake = make_client()
    res = client.post("/api/extract", json=payload())
    assert res.status_code == 200
    data = res.get_json()
    assert data["person_name"] == "Rahul"
    assert data["matched_person_id"] == 7
    assert [m["content"] for m in data["memories"]] == [
        "Learning Kotlin", "Preparing for a hackathon next month"]  # deduped + whitespace-normalised
    assert data["commitments"][0]["due_date"] == "2026-11-27"
    assert data["commitments"][0]["status"] == "pending"
    assert data["important_dates"][0]["date"] is None
    assert data["requires_user_confirmation"] is True
    assert fake.calls[0].reference_date == date(2026, 11, 26)


def test_rejects_bad_requests(make_client):
    client, fake = make_client()
    assert client.post("/api/extract", data="nope", content_type="text/plain").status_code == 400
    assert client.post("/api/extract", json=payload(note="")).status_code == 400
    assert client.post("/api/extract", json=payload(note="   ")).status_code == 400
    assert client.post("/api/extract", json=payload(reference_date="tomorrow")).status_code == 400
    assert client.post("/api/extract", json=payload(note="x" * 201)).status_code == 413
    assert fake.calls == []


def test_token_required_when_configured(make_client):
    client, _ = make_client(token="s3cret")
    assert client.get("/api/health").status_code == 200
    assert client.post("/api/extract", json=payload()).status_code == 401
    ok = client.post("/api/extract", json=payload(), headers={"X-App-Token": "s3cret"})
    assert ok.status_code == 200


def test_extractor_error_is_surfaced(make_client):
    client, _ = make_client(result=ExtractionError("AI service is busy.", 503))
    res = client.post("/api/extract", json=payload())
    assert res.status_code == 503
    assert res.get_json()["error"] == "AI service is busy."


def _raw(commitments=(), dates=()):
    return RawExtraction(person_name=None, summary="s", memories=[],
                         commitments=list(commitments), important_dates=list(dates),
                         follow_up_suggestion=None)


def test_invented_or_invalid_dates_are_dropped():
    ref = date(2026, 11, 26)
    raw = _raw(commitments=[
        {"description": "A", "due_date": "2026-12-01", "due_date_text": None},       # no phrase -> invented
        {"description": "B", "due_date": "2026-02-30", "due_date_text": "the 30th"},  # impossible date
        {"description": "C", "due_date": "1999-01-01", "due_date_text": "back then"}, # implausible
        {"description": "D", "due_date": "2026-11-28", "due_date_text": "Saturday"},  # fine
        {"description": "", "due_date": None, "due_date_text": None},                 # empty -> removed
    ])
    result = validate_extraction(raw, ref, [])
    assert [(c.description, c.due_date) for c in result.commitments] == [
        ("A", None), ("B", None), ("C", None), ("D", date(2026, 11, 28))]
    assert len(result.warnings) == 3


def test_preselected_name_used_when_model_unsure():
    result = validate_extraction(_raw(), date(2026, 11, 26),
                                 [KnownPerson(id=3, name="Priya Nair")], preselected_name="Priya Nair")
    assert result.person_name == "Priya Nair"
    assert result.matched_person_id == 3


def test_match_person():
    known = [KnownPerson(id=1, name="Rahul Sharma"), KnownPerson(id=2, name="Rahul Verma"),
             KnownPerson(id=3, name="Priya")]
    assert match_person("rahul sharma", known) == 1
    assert match_person("Rahul", known) is None   # ambiguous first name
    assert match_person("Priya", known) == 3
    assert match_person("Unknown", known) is None
    assert match_person(None, known) is None


def test_user_message_wraps_note_and_reference_date():
    msg = build_user_message(ExtractRequest(note="hello", reference_date=date(2026, 11, 26),
                                            person_name="Rahul"))
    assert "2026-11-26 (Thursday)" in msg
    assert "<note>\nhello\n</note>" in msg
    assert "Rahul" in msg
