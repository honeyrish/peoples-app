from datetime import date

import pytest

from app.services.validation import resolve_relative

FRI = date(2026, 11, 27)  # a Friday


@pytest.mark.parametrize("phrase,expected", [
    ("today", FRI),
    ("tonight", FRI),
    ("tomorrow", date(2026, 11, 28)),
    ("by tomorrow evening", date(2026, 11, 28)),
    ("day after tomorrow", date(2026, 11, 29)),
    ("Monday evening", date(2026, 11, 30)),
    ("by Monday", date(2026, 11, 30)),
    ("this Saturday", date(2026, 11, 28)),
    ("Saturday", date(2026, 11, 28)),
    ("next Saturday", date(2026, 12, 5)),
    ("next Monday", date(2026, 11, 30)),
    ("Friday", date(2026, 12, 4)),          # same weekday: the coming one, not today
    ("next Friday", date(2026, 12, 4)),
    ("December 10th", None),                # left to the model
    ("next month", None),
    (None, None),
])
def test_resolve_relative(phrase, expected):
    assert resolve_relative(phrase, FRI) == expected


def test_extraction_overrides_model_weekday_arithmetic(make_client):
    raw = {
        "person_name": "Priya", "summary": "Call.", "memories": [],
        "commitments": [{"description": "Meet for coffee", "due_date": "2026-11-28",
                         "due_date_text": "next Saturday"}],
        "important_dates": [], "follow_up_suggestion": None,
    }
    client, _ = make_client(result=raw)
    res = client.post("/api/extract", json={"note": "Meet for coffee next Saturday",
                                            "reference_date": "2026-11-27"})
    assert res.get_json()["commitments"][0]["due_date"] == "2026-12-05"
