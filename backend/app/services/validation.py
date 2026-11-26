"""Server-side validation of model output before it reaches the app.

The model is a suggestion engine; this module enforces the rules the app relies on:
dates are real ISO dates grounded in a phrase from the note, nothing is empty or
duplicated, and lengths are bounded.
"""

from datetime import date, timedelta
from typing import Optional

from app.schemas import (
    Commitment,
    ExtractionResult,
    ImportantDate,
    KnownPerson,
    Memory,
    RawExtraction,
)

MAX_TEXT = 500
MAX_ITEMS = 25
# Commitments due more than this far in the past/future are almost certainly wrong.
MAX_PAST = timedelta(days=366)
MAX_FUTURE = timedelta(days=366 * 10)


def _clean(text: Optional[str]) -> Optional[str]:
    if text is None:
        return None
    text = " ".join(text.split())
    return text[:MAX_TEXT] if text else None


def _parse_date(
    value: Optional[str],
    source_text: Optional[str],
    reference: date,
    label: str,
    warnings: list[str],
) -> Optional[date]:
    if value is None:
        return None
    if not _clean(source_text):
        warnings.append(f"Dropped date for '{label}': no supporting phrase in the note.")
        return None
    try:
        parsed = date.fromisoformat(value.strip())
    except ValueError:
        warnings.append(f"Dropped date for '{label}': '{value}' is not a valid date.")
        return None
    if parsed < reference - MAX_PAST or parsed > reference + MAX_FUTURE:
        warnings.append(f"Dropped date for '{label}': {parsed} is outside the plausible range.")
        return None
    return parsed


def match_person(name: Optional[str], known: list[KnownPerson]) -> Optional[int]:
    """Exact (case-insensitive) full-name match, else a unique first-name match."""
    if not name:
        return None
    target = name.strip().casefold()
    exact = [p.id for p in known if p.name.strip().casefold() == target]
    if len(exact) == 1:
        return exact[0]
    first = target.split()[0]
    by_first = [p.id for p in known if p.name.strip().casefold().split()[:1] == [first]]
    return by_first[0] if len(by_first) == 1 else None


def validate_extraction(
    raw: RawExtraction,
    reference_date: date,
    known_people: list[KnownPerson],
    preselected_name: Optional[str] = None,
) -> ExtractionResult:
    warnings: list[str] = []

    memories: list[Memory] = []
    seen: set[str] = set()
    for m in raw.memories:
        content = _clean(m.content)
        if content and content.casefold() not in seen:
            seen.add(content.casefold())
            memories.append(Memory(content=content, category=m.category))

    commitments: list[Commitment] = []
    seen.clear()
    for c in raw.commitments:
        desc = _clean(c.description)
        if not desc or desc.casefold() in seen:
            continue
        seen.add(desc.casefold())
        commitments.append(
            Commitment(
                description=desc,
                due_date=_parse_date(c.due_date, c.due_date_text, reference_date, desc, warnings),
                due_date_text=_clean(c.due_date_text),
            )
        )

    dates: list[ImportantDate] = []
    seen.clear()
    for d in raw.important_dates:
        title = _clean(d.title)
        if not title or title.casefold() in seen:
            continue
        seen.add(title.casefold())
        dates.append(
            ImportantDate(
                title=title,
                date=_parse_date(d.date, d.date_text, reference_date, title, warnings),
                date_text=_clean(d.date_text),
                event_type=d.event_type,
            )
        )

    person_name = _clean(raw.person_name) or _clean(preselected_name)
    return ExtractionResult(
        person_name=person_name,
        matched_person_id=match_person(person_name, known_people),
        summary=_clean(raw.summary) or "",
        memories=memories[:MAX_ITEMS],
        commitments=commitments[:MAX_ITEMS],
        important_dates=dates[:MAX_ITEMS],
        follow_up_suggestion=_clean(raw.follow_up_suggestion),
        warnings=warnings,
    )
