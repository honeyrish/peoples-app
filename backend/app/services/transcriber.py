"""Speech-to-text for voice notes (Groq Whisper).

Used regardless of AI_PROVIDER: Claude has no speech-to-text API, so voice
notes need GROQ_API_KEY. The audio is not stored or logged.
"""

import logging
import os
from typing import Optional, Protocol

from app.services.claude import AIServiceError

log = logging.getLogger(__name__)

# Whisper's well-known "hallucinations" on silence or noise. When the WHOLE
# transcript is one of these, there was no real speech. (Groq reports
# no_speech_prob = 0.0 even for pure silence, so it can't be used instead.)
SILENCE_HALLUCINATIONS = {
    "thank you", "thank you very much", "thanks for watching", "thanks for watching!",
    "thank you for watching", "outro music", "music", "you", "bye", "bye bye",
    "subtitles by the amara.org community", "please subscribe", ".", "",
}


def _norm(text: str) -> str:
    kept = "".join(ch if ch.isalnum() or ch.isspace() else " " for ch in text.lower())
    return " ".join(kept.split())


def strip_hallucination(text: str, hint: Optional[str] = None) -> str:
    """Returns "" when the transcript is only a typical silence hallucination,
    or just repeats part of the spelling hint (Whisper echoes its prompt when
    it hears nothing)."""
    key = _norm(text)
    if key in {_norm(h) for h in SILENCE_HALLUCINATIONS}:
        return ""
    if hint and key and key in _norm(hint):
        return ""
    return text


# Formats Groq accepts; the app records AAC in an .m4a container.
ALLOWED_EXTENSIONS = {"flac", "mp3", "mp4", "mpeg", "mpga", "m4a", "ogg", "wav", "webm"}


class Transcriber(Protocol):
    def transcribe(self, audio: bytes, filename: str, language: Optional[str],
                   hint: Optional[str] = None) -> str: ...


class GroqTranscriber:
    def __init__(self, model: str, client=None):
        self.model = model
        self._client = client

    def _get_client(self):
        if self._client is None:
            import groq

            if not os.getenv("GROQ_API_KEY"):
                raise AIServiceError(
                    "Voice notes are not set up: the backend needs GROQ_API_KEY.", 503)
            self._client = groq.Groq(max_retries=2, timeout=120.0)
        return self._client

    def transcribe(self, audio: bytes, filename: str, language: Optional[str],
                   hint: Optional[str] = None) -> str:
        import groq

        client = self._get_client()
        try:
            result = client.audio.transcriptions.create(
                model=self.model,
                file=(filename, audio),
                language=language or groq.omit,
                # Spelling hint (e.g. the user's contact names) for proper nouns.
                prompt=hint or groq.omit,
                response_format="json",
                temperature=0.0,
            )
        except groq.AuthenticationError as e:
            raise AIServiceError("Voice notes are not set up correctly (check GROQ_API_KEY).", 503) from e
        except groq.RateLimitError as e:
            raise AIServiceError("Transcription is busy (rate limit). Try again shortly.", 503) from e
        except groq.BadRequestError as e:
            # Never log the body; it could echo the transcript.
            log.error("Groq transcription rejected (status %s)", e.status_code)
            raise AIServiceError("The recording could not be transcribed. Try recording again.", 422) from e
        except groq.APIStatusError as e:
            log.error("Groq transcription error (status %s)", e.status_code)
            raise AIServiceError("Transcription service error.", 502) from e
        except groq.APIConnectionError as e:
            raise AIServiceError("Could not reach the transcription service.", 503) from e
        return strip_hallucination(" ".join((getattr(result, "text", "") or "").split()), hint)


class FakeTranscriber:
    """Deterministic transcriber for tests."""

    def __init__(self, result: str | Exception = "hello"):
        self.result = result
        self.calls: list[tuple[int, str, Optional[str]]] = []
        self.hints: list[Optional[str]] = []

    def transcribe(self, audio: bytes, filename: str, language: Optional[str],
                   hint: Optional[str] = None) -> str:
        self.calls.append((len(audio), filename, language))
        self.hints.append(hint)
        if isinstance(self.result, Exception):
            raise self.result
        return self.result
