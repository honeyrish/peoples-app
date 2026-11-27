import hmac

from flask import Blueprint, current_app, jsonify, request
from pydantic import ValidationError

from app.schemas import AskRequest, ExtractRequest, SuggestRequest
from app.services.advisor import ground_suggestion
from app.services.insights import (
    BriefingRequest,
    PersonRecordsRequest,
    SpeakerRequest,
    check_turns,
    ground_brief,
    ground_briefing,
    ground_ideas,
)
from app.services.assistant import ground_answer
from app.config import TEXT_BODY_LIMIT
from app.services.claude import AIServiceError
from app.services.transcriber import ALLOWED_EXTENSIONS
from app.services.validation import validate_extraction

api = Blueprint("api", __name__, url_prefix="/api")


def _error(message: str, status: int, **extra):
    return jsonify({"error": message, **extra}), status


@api.before_request
def check_client_token():
    expected = current_app.config["APP"].app_client_token
    if not expected or request.endpoint == "api.health":
        return None
    supplied = request.headers.get("X-App-Token", "")
    if not hmac.compare_digest(supplied.encode(), expected.encode()):
        return _error("Unauthorized", 401)
    return None


@api.before_request
def limit_text_bodies():
    # Only voice notes may be large; keep JSON endpoints small.
    if request.endpoint != "api.transcribe" and (request.content_length or 0) > TEXT_BODY_LIMIT:
        return _error("Request too large", 413)
    return None


@api.before_request
def rate_limit():
    if request.endpoint == "api.health":
        return None
    # Per app token when set (one per install/user), else per client IP.
    key = request.headers.get("X-App-Token") or request.remote_addr or "unknown"
    retry_after = current_app.config["RATE_LIMITER"].check(key)
    if retry_after:
        response, status = _error("Too many AI requests. Try again in a minute.", 429)
        response.headers["Retry-After"] = str(int(retry_after) + 1)
        return response, status
    return None


@api.get("/health")
def health():
    return jsonify({"status": "ok"})


@api.post("/extract")
def extract():
    cfg = current_app.config["APP"]
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return _error("Request body must be a JSON object.", 400)
    try:
        req = ExtractRequest.model_validate(body)
    except ValidationError as e:
        return _error("Invalid request.", 400, details=e.errors(include_url=False, include_context=False))

    if not req.note.strip():
        return _error("Note is empty.", 400)
    if len(req.note) > cfg.max_note_chars:
        return _error(f"Note exceeds {cfg.max_note_chars} characters.", 413)

    try:
        raw = current_app.config["EXTRACTOR"].extract(req)
    except AIServiceError as e:
        return _error(str(e), e.status)

    result = validate_extraction(raw, req.reference_date, req.known_people, req.person_name)
    return jsonify(result.model_dump(mode="json"))


@api.post("/ask")
def ask():
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return _error("Request body must be a JSON object.", 400)
    try:
        req = AskRequest.model_validate(body)
    except ValidationError as e:
        return _error("Invalid request.", 400, details=e.errors(include_url=False, include_context=False))
    if not req.question.strip():
        return _error("Question is empty.", 400)
    refs = [r.ref for r in req.records]
    if len(refs) != len(set(refs)):
        return _error("Record refs must be unique.", 400)

    try:
        raw = current_app.config["ASSISTANT"].ask(req)
    except AIServiceError as e:
        return _error(str(e), e.status)

    return jsonify(ground_answer(raw, req).model_dump(mode="json"))


@api.post("/suggest-follow-up")
def suggest_follow_up():
    """When to reach out to one person next, why, and what to bring up."""
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return _error("Request body must be a JSON object.", 400)
    try:
        req = SuggestRequest.model_validate(body)
    except ValidationError as e:
        return _error("Invalid request.", 400, details=e.errors(include_url=False, include_context=False))
    refs = [r.ref for r in req.records]
    if len(refs) != len(set(refs)):
        return _error("Record refs must be unique.", 400)

    try:
        raw = current_app.config["ADVISOR"].suggest(req)
    except AIServiceError as e:
        return _error(str(e), e.status)
    return jsonify(ground_suggestion(raw, req).model_dump(mode="json"))


@api.post("/transcribe")
def transcribe():
    """Voice note -> text. Multipart form: `audio` (file), optional `language`
    (ISO-639-1, e.g. "en") and `hint` (e.g. contact names, to spell them
    right). The audio is not stored or logged."""
    cfg = current_app.config["APP"]
    upload = request.files.get("audio")
    if upload is None or not upload.filename:
        return _error("Attach the recording as the 'audio' file field.", 400)
    ext = upload.filename.rsplit(".", 1)[-1].lower() if "." in upload.filename else ""
    if ext not in ALLOWED_EXTENSIONS:
        return _error(f"Unsupported audio format '.{ext}'.", 415)
    audio = upload.read(cfg.max_audio_mb * 1024 * 1024 + 1)
    if not audio:
        return _error("The recording is empty.", 400)
    if len(audio) > cfg.max_audio_mb * 1024 * 1024:
        return _error(f"Recording is larger than {cfg.max_audio_mb} MB.", 413)
    language = (request.form.get("language") or "").strip().lower() or None
    if language is not None and not (len(language) == 2 and language.isalpha()):
        return _error("language must be a two-letter code such as 'en'.", 400)
    # Optional spelling hint (contact names); Whisper reads only ~224 tokens.
    hint = " ".join((request.form.get("hint") or "").split())[:500] or None

    try:
        text = current_app.config["TRANSCRIBER"].transcribe(audio, f"note.{ext}", language, hint)
    except AIServiceError as e:
        return _error(str(e), e.status)
    return jsonify({"text": text[: cfg.max_note_chars]})


def _parse(model):
    """Parses the JSON body into [model]; returns (request, None) or (None, error)."""
    body = request.get_json(silent=True)
    if not isinstance(body, dict):
        return None, _error("Request body must be a JSON object.", 400)
    try:
        req = model.model_validate(body)
    except ValidationError as e:
        return None, _error("Invalid request.", 400,
                            details=e.errors(include_url=False, include_context=False))
    records = getattr(req, "records", None)
    if records is not None:
        refs = [r.ref for r in records]
        if len(refs) != len(set(refs)):
            return None, _error("Record refs must be unique.", 400)
    return req, None


def _insight(method, req):
    try:
        return getattr(current_app.config["INSIGHTS"], method)(req), None
    except AIServiceError as e:
        return None, _error(str(e), e.status)


@api.post("/brief")
def brief():
    """"Before you meet": a short refresher on one person."""
    req, err = _parse(PersonRecordsRequest)
    if err:
        return err
    raw, err = _insight("brief", req)
    return err or jsonify(ground_brief(raw, req).model_dump(mode="json"))


@api.post("/ideas")
def ideas():
    """Gift or plan ideas for one person, based on their records."""
    req, err = _parse(PersonRecordsRequest)
    if err:
        return err
    raw, err = _insight("ideas", req)
    return err or jsonify(ground_ideas(raw, req).model_dump(mode="json"))


@api.post("/briefing")
def briefing():
    """The morning briefing summary from today's items."""
    req, err = _parse(BriefingRequest)
    if err:
        return err
    raw, err = _insight("briefing", req)
    return err or jsonify(ground_briefing(raw, req).model_dump(mode="json"))


@api.post("/label-speakers")
def label_speakers():
    """Best-guess "You:" / "<person>:" labels for a call transcript."""
    req, err = _parse(SpeakerRequest)
    if err:
        return err
    raw, err = _insight("speakers", req)
    return err or jsonify(check_turns(raw, req.transcript).model_dump(mode="json"))
