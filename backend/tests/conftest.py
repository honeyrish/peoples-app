import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app import create_app  # noqa: E402
from app.config import Config  # noqa: E402
from app.services.advisor import FakeAdvisor  # noqa: E402
from app.services.assistant import FakeAssistant  # noqa: E402
from app.services.insights import FakeInsights  # noqa: E402
from app.services.extractor import FakeExtractor  # noqa: E402

RAHUL_RAW = {
    "person_name": "Rahul",
    "summary": "Met Rahul, who is learning Kotlin and preparing for a hackathon.",
    "memories": [
        {"content": "Learning Kotlin", "category": "activity"},
        {"content": "  learning   kotlin ", "category": "activity"},
        {"content": "Preparing for a hackathon next month", "category": "activity"},
    ],
    "commitments": [
        {"description": "Send Android resources", "due_date": "2026-11-27", "due_date_text": "tomorrow"}
    ],
    "important_dates": [
        {"title": "Hackathon", "date": None, "date_text": "next month", "event_type": "competition"}
    ],
    "follow_up_suggestion": "Check in before the hackathon.",
}


@pytest.fixture
def make_client():
    def _make(result=RAHUL_RAW, token="", answer=None, suggestion=None, insights=None):
        fake = FakeExtractor(result)
        assistant = FakeAssistant(answer if answer is not None else
                                  {"answer": "", "facts": [], "suggestions": []})
        app = create_app(Config(app_client_token=token, max_note_chars=200),
                         extractor=fake, assistant=assistant,
                         advisor=FakeAdvisor(suggestion if suggestion is not None else {
                             "suggested_date": None, "reason": "", "talking_points": [],
                             "message": None}),
                         insights=FakeInsights(insights))
        app.testing = True
        client = app.test_client()
        client.assistant = assistant  # for assertions
        client.advisor = app.config["ADVISOR"]
        client.insights = app.config["INSIGHTS"]
        return client, fake

    return _make
