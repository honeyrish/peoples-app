"""Request/response models for the extraction API.

`RawExtraction` mirrors exactly what the model is asked to return (see
EXTRACTION_JSON_SCHEMA). `ExtractionResult` is what we send to the app after
server-side validation.
"""

from datetime import date
from typing import Literal, Optional

from pydantic import BaseModel, Field

MemoryCategory = Literal[
    "interest", "hobby", "activity", "milestone", "preference", "work", "education", "other"
]
EventType = Literal[
    "birthday", "anniversary", "interview", "exam", "competition", "meeting",
    "deadline", "milestone", "travel", "health", "moving", "other",
]


class KnownPerson(BaseModel):
    id: int
    name: str


class ExtractRequest(BaseModel):
    note: str = Field(min_length=1)
    # Date the conversation happened (used to resolve "tomorrow", "next month").
    reference_date: date
    # Optional: the person the note was written from, if preselected in the app.
    person_name: Optional[str] = None
    # Optional: people already in the user's database, to help name matching.
    known_people: list[KnownPerson] = Field(default_factory=list, max_length=500)


# ---- Shapes returned by the model -------------------------------------------------

class RawMemory(BaseModel):
    content: str
    category: MemoryCategory


class RawCommitment(BaseModel):
    description: str
    due_date: Optional[str]
    due_date_text: Optional[str]


class RawImportantDate(BaseModel):
    title: str
    date: Optional[str]
    date_text: Optional[str]
    event_type: EventType


class RawExtraction(BaseModel):
    person_name: Optional[str]
    summary: str
    memories: list[RawMemory]
    commitments: list[RawCommitment]
    important_dates: list[RawImportantDate]
    follow_up_suggestion: Optional[str]


def _nullable_string() -> dict:
    return {"anyOf": [{"type": "string"}, {"type": "null"}]}


EXTRACTION_JSON_SCHEMA: dict = {
    "type": "object",
    "properties": {
        "person_name": _nullable_string(),
        "summary": {"type": "string"},
        "memories": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "content": {"type": "string"},
                    "category": {"type": "string", "enum": list(MemoryCategory.__args__)},
                },
                "required": ["content", "category"],
                "additionalProperties": False,
            },
        },
        "commitments": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "description": {"type": "string"},
                    "due_date": _nullable_string(),
                    "due_date_text": _nullable_string(),
                },
                "required": ["description", "due_date", "due_date_text"],
                "additionalProperties": False,
            },
        },
        "important_dates": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "title": {"type": "string"},
                    "date": _nullable_string(),
                    "date_text": _nullable_string(),
                    "event_type": {"type": "string", "enum": list(EventType.__args__)},
                },
                "required": ["title", "date", "date_text", "event_type"],
                "additionalProperties": False,
            },
        },
        "follow_up_suggestion": _nullable_string(),
    },
    "required": [
        "person_name", "summary", "memories", "commitments",
        "important_dates", "follow_up_suggestion",
    ],
    "additionalProperties": False,
}


# ---- Assistant (natural-language questions over the user's records) ---------------

RecordKind = Literal["person", "memory", "promise", "conversation", "date"]


class AskRecord(BaseModel):
    # Short id the model cites, e.g. "m12" (memory 12). Unique within a request.
    ref: str = Field(pattern=r"^[pmcvd]\d{1,9}$")
    kind: RecordKind
    person: Optional[str] = Field(default=None, max_length=200)
    text: str = Field(min_length=1, max_length=1500)
    date: Optional[str] = Field(default=None, max_length=40)


class AskRequest(BaseModel):
    question: str = Field(min_length=1, max_length=500)
    today: date
    records: list[AskRecord] = Field(default_factory=list, max_length=400)


class RawFact(BaseModel):
    text: str
    refs: list[str]


class RawAnswer(BaseModel):
    answer: str
    facts: list[RawFact]
    suggestions: list[str]


ANSWER_JSON_SCHEMA: dict = {
    "type": "object",
    "properties": {
        "answer": {"type": "string"},
        "facts": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "text": {"type": "string"},
                    "refs": {"type": "array", "items": {"type": "string"}},
                },
                "required": ["text", "refs"],
                "additionalProperties": False,
            },
        },
        "suggestions": {"type": "array", "items": {"type": "string"}},
    },
    "required": ["answer", "facts", "suggestions"],
    "additionalProperties": False,
}


class Fact(BaseModel):
    text: str
    refs: list[str]


class AnswerResult(BaseModel):
    answer: str
    # Statements backed by at least one record the app sent.
    facts: list[Fact]
    # AI-generated ideas; not facts. The app labels these separately.
    suggestions: list[str]
    # False when the model's answer could not be tied to any record.
    grounded: bool
    warnings: list[str] = Field(default_factory=list)


# ---- Shapes returned to the app ---------------------------------------------------

class Memory(BaseModel):
    content: str
    category: MemoryCategory


class Commitment(BaseModel):
    description: str
    due_date: Optional[date]
    due_date_text: Optional[str]
    status: Literal["pending"] = "pending"


class ImportantDate(BaseModel):
    title: str
    date: Optional[date]
    date_text: Optional[str]
    event_type: EventType


class ExtractionResult(BaseModel):
    person_name: Optional[str]
    matched_person_id: Optional[int]
    summary: str
    memories: list[Memory]
    commitments: list[Commitment]
    important_dates: list[ImportantDate]
    follow_up_suggestion: Optional[str]
    warnings: list[str] = Field(default_factory=list)
    requires_user_confirmation: Literal[True] = True


# ---- Personalised follow-up suggestion --------------------------------------------

class FollowUpPerson(BaseModel):
    name: str = Field(min_length=1, max_length=200)
    category: Optional[str] = Field(default=None, max_length=50)
    contact_frequency_days: Optional[int] = Field(default=None, ge=1, le=3650)
    last_contacted: Optional[date] = None
    next_follow_up: Optional[date] = None
    # Human-readable availability, e.g. "Mon, Wed, Fri 18:00-21:00".
    availability: Optional[str] = Field(default=None, max_length=200)


class SuggestRequest(BaseModel):
    today: date
    person: FollowUpPerson
    # Same record shape as /api/ask, all about this person.
    records: list[AskRecord] = Field(default_factory=list, max_length=200)


class RawTalkingPoint(BaseModel):
    text: str
    refs: list[str]


class RawSuggestion(BaseModel):
    suggested_date: Optional[str]
    reason: str
    talking_points: list[RawTalkingPoint]
    message: Optional[str]


SUGGESTION_JSON_SCHEMA: dict = {
    "type": "object",
    "properties": {
        "suggested_date": _nullable_string(),
        "reason": {"type": "string"},
        "talking_points": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "text": {"type": "string"},
                    "refs": {"type": "array", "items": {"type": "string"}},
                },
                "required": ["text", "refs"],
                "additionalProperties": False,
            },
        },
        "message": _nullable_string(),
    },
    "required": ["suggested_date", "reason", "talking_points", "message"],
    "additionalProperties": False,
}


class FollowUpSuggestion(BaseModel):
    # None when the model gave no usable date; the app keeps its own schedule.
    suggested_date: Optional[date]
    reason: str
    # Things to bring up, each backed by the user's records.
    talking_points: list[Fact]
    # Optional draft opener the user can copy; AI-written, not a fact.
    message: Optional[str]
    warnings: list[str] = Field(default_factory=list)
