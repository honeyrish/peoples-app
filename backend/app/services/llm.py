"""Provider-neutral "give me JSON matching this schema" interface.

`AI_PROVIDER` in .env picks the backend: "anthropic" (Claude) or "groq".
Extraction and the assistant only depend on the `LLM` protocol.
"""

import json
import logging
from typing import Protocol

from app.config import Config
from app.services.claude import AIServiceError, call_structured, make_client

log = logging.getLogger(__name__)


class LLM(Protocol):
    def generate_json(
        self, *, system: str, user: str, schema: dict, schema_name: str, effort: str
    ) -> dict:
        """Returns the parsed JSON object; raises AIServiceError on failure."""
        ...


class ClaudeLLM:
    def __init__(self, model: str, client=None):
        self.model = model
        self.client = client or make_client()

    def generate_json(self, *, system, user, schema, schema_name, effort):
        return call_structured(
            self.client, model=self.model, system=system, user=user, schema=schema, effort=effort
        )


class GroqLLM:
    """Groq chat completions with strict JSON-schema output."""

    def __init__(self, model: str, client=None):
        self.model = model
        self._client = client  # created lazily: Groq() raises when no key is set

    def _get_client(self):
        if self._client is None:
            import groq

            try:
                self._client = groq.Groq(max_retries=2, timeout=90.0)
            except groq.GroqError as e:
                log.error("Groq client misconfigured: %s", e)
                raise AIServiceError("AI service is not configured (no GROQ_API_KEY).", 503) from e
        return self._client

    def generate_json(self, *, system, user, schema, schema_name, effort):
        import groq

        client = self._get_client()
        try:
            response = client.chat.completions.create(
                model=self.model,
                messages=[
                    {"role": "system", "content": system},
                    {"role": "user", "content": user},
                ],
                response_format={
                    "type": "json_schema",
                    "json_schema": {"name": schema_name, "strict": True, "schema": schema},
                },
                # Groq's reasoning models accept low/medium/high.
                reasoning_effort=effort if effort in ("low", "medium", "high") else "medium",
                max_completion_tokens=8000,
            )
        except groq.AuthenticationError as e:
            log.error("Groq authentication failed: %s", e)
            raise AIServiceError("AI service is not configured correctly (check GROQ_API_KEY).", 503) from e
        except groq.RateLimitError as e:
            raise AIServiceError("AI service is busy (rate limit). Try again shortly.", 503) from e
        except groq.BadRequestError as e:
            # Never log the body: Groq echoes the failed generation (personal data).
            log.error("Groq bad request (status %s)", e.status_code)
            raise AIServiceError("AI request was rejected.", 502) from e
        except groq.APIStatusError as e:
            log.error("Groq API error (status %s, %s)", e.status_code, type(e).__name__)
            raise AIServiceError("AI service error.", 502) from e
        except groq.APIConnectionError as e:
            raise AIServiceError("Could not reach the AI service.", 503) from e

        choice = response.choices[0] if response.choices else None
        if choice is None:
            raise AIServiceError("AI returned no content.")
        if choice.finish_reason == "length":
            raise AIServiceError("The request is too large to process in one go.", 422)
        try:
            data = json.loads(choice.message.content or "")
        except json.JSONDecodeError as e:
            log.error("Groq returned invalid JSON: %s", e)
            raise AIServiceError("AI returned malformed data.") from e
        if not isinstance(data, dict):
            raise AIServiceError("AI returned malformed data.")
        return data


def make_llm(config: Config, client=None) -> LLM:
    if config.ai_provider == "groq":
        return GroqLLM(model=config.groq_model, client=client)
    return ClaudeLLM(model=config.ai_model, client=client)
