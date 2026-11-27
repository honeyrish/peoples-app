from app.services.claude import AIServiceError

PERSON = {"name": "Priya", "category": "friend", "last_contacted": "2026-11-20"}
RECORDS = [
    {"ref": "m4", "kind": "memory", "text": "Loves chess"},
    {"ref": "d2", "kind": "date", "text": "GATE exam", "date": "2027-01-12"},
    {"ref": "c3", "kind": "promise", "text": "Send DBMS notes (pending)", "date": "2026-11-30"},
]


def body(**kw):
    b = {"today": "2026-11-28", "person": PERSON, "records": RECORDS}
    b.update(kw)
    return b


def test_brief_keeps_grounded_facts(make_client):
    client, _ = make_client(insights={"brief": {
        "summary": " Priya is a friend preparing for GATE. ",
        "facts": [{"text": "You promised DBMS notes", "refs": ["c3"]},
                  {"text": "She got a new job", "refs": ["m99"]}],
        "questions": ["How's GATE prep?", "", "a", "b", "c", "d"],
    }})
    data = client.post("/api/brief", json=body()).get_json()
    assert data["summary"] == "Priya is a friend preparing for GATE."
    assert data["facts"] == [{"text": "You promised DBMS notes", "refs": ["c3"]}]
    assert len(data["questions"]) == 4
    assert data["warnings"] == ["Ignored 1 statement(s) not backed by your records."]


def test_ideas_need_refs(make_client):
    client, _ = make_client(insights={"ideas": {"ideas": [
        {"title": "Travel chess set", "why": "She loves chess.", "refs": ["m4"]},
        {"title": "Concert tickets", "why": "Generic.", "refs": []},
    ]}})
    data = client.post("/api/ideas", json=body(occasion="birthday")).get_json()
    assert [i["title"] for i in data["ideas"]] == ["Travel chess set"]
    assert client.insights.calls[0][1].occasion == "birthday"


def test_briefing(make_client):
    client, _ = make_client(insights={"briefing": {
        "headline": "Two things today.",
        "lines": [{"text": "Send Priya the DBMS notes.", "refs": ["c3"]},
                  {"text": "Call mum.", "refs": ["p77"]}],
    }})
    res = client.post("/api/briefing", json={"today": "2026-11-28", "records": RECORDS})
    data = res.get_json()
    assert data["headline"] == "Two things today."
    assert [l["text"] for l in data["lines"]] == ["Send Priya the DBMS notes."]


TRANSCRIPT = "Hi Priya, how are you? I'm good. I will send you the DBMS notes by Monday."


def test_speaker_labels_reliable(make_client):
    client, _ = make_client(insights={"speakers": {"turns": [
        {"speaker": "user", "text": "Hi Priya, how are you?"},
        {"speaker": "other", "text": "I'm good."},
        {"speaker": "user", "text": "I will send you the DBMS notes by Monday."},
    ]}})
    data = client.post("/api/label-speakers",
                       json={"transcript": TRANSCRIPT, "person_name": "Priya"}).get_json()
    assert data["reliable"] is True
    assert [t["speaker"] for t in data["turns"]] == ["user", "other", "user"]


def test_speaker_labels_that_drop_or_invent_text_are_unreliable(make_client):
    for turns in (
        [{"speaker": "user", "text": "Hi Priya."}],  # most text dropped
        [{"speaker": "user", "text": TRANSCRIPT + " Also I owe you money and a car."}],  # invented
    ):
        client, _ = make_client(insights={"speakers": {"turns": turns}})
        data = client.post("/api/label-speakers",
                           json={"transcript": TRANSCRIPT, "person_name": "Priya"}).get_json()
        assert data["reliable"] is False


def test_errors_and_validation(make_client):
    client, _ = make_client(insights={"brief": AIServiceError("AI service is busy.", 503)})
    res = client.post("/api/brief", json=body())
    assert res.status_code == 503
    assert client.post("/api/brief", json=[]).status_code == 400
    assert client.post("/api/ideas", json=body(records=[RECORDS[0], RECORDS[0]])).status_code == 400
    assert client.post("/api/label-speakers", json={"transcript": "", "person_name": "x"}).status_code == 400


def test_new_endpoints_require_token(make_client):
    client, _ = make_client(token="s3cret")
    for path in ("/api/brief", "/api/ideas", "/api/briefing", "/api/label-speakers"):
        assert client.post(path, json={}).status_code == 401
