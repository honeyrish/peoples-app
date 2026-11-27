from app.schemas import SuggestRequest
from app.services.advisor import build_user_message

RECORDS = [
    {"ref": "m4", "kind": "memory", "text": "Preparing for GATE exam"},
    {"ref": "d2", "kind": "date", "text": "GATE exam", "date": "2027-01-12"},
    {"ref": "c3", "kind": "promise", "text": "Send DBMS notes (pending)", "date": "2026-12-04"},
]


def body(**overrides):
    b = {
        "today": "2026-11-27",
        "person": {"name": "Priya", "category": "friend", "contact_frequency_days": 14,
                   "last_contacted": "2026-11-20", "availability": "Sat, Sun 10:00-20:00"},
        "records": RECORDS,
    }
    b.update(overrides)
    return b


def test_suggestion_is_grounded(make_client):
    client, _ = make_client(suggestion={
        "suggested_date": "2026-12-03",
        "reason": "  Just before the DBMS notes are due. ",
        "talking_points": [
            {"text": "Ask how GATE prep is going", "refs": ["m4", "d2", "m4"]},
            {"text": "Ask about her new job", "refs": ["m99"]},  # not a real record
            {"text": "Uncited", "refs": []},
        ],
        "message": "Hey Priya! How's the GATE prep going?",
    })
    res = client.post("/api/suggest-follow-up", json=body())
    assert res.status_code == 200
    data = res.get_json()
    assert data["suggested_date"] == "2026-12-03"
    assert data["reason"] == "Just before the DBMS notes are due."
    assert data["talking_points"] == [{"text": "Ask how GATE prep is going", "refs": ["m4", "d2"]}]
    assert data["message"] == "Hey Priya! How's the GATE prep going?"
    assert data["warnings"] == ["Ignored 2 talking point(s) not backed by your records."]
    assert client.advisor.calls[0].person.name == "Priya"


def test_past_date_becomes_today_and_bad_dates_are_dropped(make_client):
    raw = {"reason": "r", "talking_points": [], "message": None}
    client, _ = make_client(suggestion={**raw, "suggested_date": "2026-11-01"})
    assert client.post("/api/suggest-follow-up", json=body()).get_json()["suggested_date"] == "2026-11-27"

    for bad in ["next Friday", "2026-02-30", "2028-01-01"]:
        client, _ = make_client(suggestion={**raw, "suggested_date": bad})
        data = client.post("/api/suggest-follow-up", json=body()).get_json()
        assert data["suggested_date"] is None, bad
        assert data["warnings"], bad


def test_empty_message_and_reason_get_defaults(make_client):
    client, _ = make_client(suggestion={"suggested_date": None, "reason": " ",
                                        "talking_points": [], "message": "  "})
    data = client.post("/api/suggest-follow-up", json=body()).get_json()
    assert data["message"] is None
    assert data["reason"]


def test_rejects_bad_requests(make_client):
    client, _ = make_client()
    assert client.post("/api/suggest-follow-up", json=[]).status_code == 400
    assert client.post("/api/suggest-follow-up", json=body(person={"name": ""})).status_code == 400
    dup = [RECORDS[0], RECORDS[0]]
    assert client.post("/api/suggest-follow-up", json=body(records=dup)).status_code == 400


def test_requires_token_when_configured(make_client):
    client, _ = make_client(token="s3cret")
    assert client.post("/api/suggest-follow-up", json=body()).status_code == 401
    res = client.post("/api/suggest-follow-up", json=body(), headers={"X-App-Token": "s3cret"})
    assert res.status_code == 200


def test_prompt_lists_schedule_and_records():
    msg = build_user_message(SuggestRequest.model_validate(body()))
    assert "Today: 2026-11-27 (Friday)" in msg
    assert "2026-11-28 Sat, 2026-11-29 Sun" in msg
    assert "Wants to be in touch every 14 days" in msg
    assert "Last contacted: 2026-11-20" in msg
    assert "User's availability: Sat, Sun 10:00-20:00" in msg
    assert "[d2] (date; date: 2027-01-12) GATE exam" in msg
