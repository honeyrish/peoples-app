"""Shared Claude call: structured JSON output, refusal fallback, error mapping."""

import json
import logging

import anthropic

log = logging.getLogger(__name__)


class AIServiceError(Exception):
    """The AI service failed or returned unusable output. `status` is the HTTP
    status the API should respond with."""

    def __init__(self, message: str, status: int = 502):
        super().__init__(message)
        self.status = status


def make_client() -> anthropic.Anthropic:
    # Resolves ANTHROPIC_API_KEY (or another configured credential) from the env.
    return anthropic.Anthropic(max_retries=2, timeout=90.0)


def call_structured(
    client: anthropic.Anthropic,
    *,
    model: str,
    system: str,
    user: str,
    schema: dict,
    effort: str,
    max_tokens: int = 16000,
) -> dict:
    """Sends one request whose reply must match `schema`; returns the parsed JSON."""
    try:
        response = client.beta.messages.create(
            model=model,
            max_tokens=max_tokens,
            system=system,
            messages=[{"role": "user", "content": user}],
            output_config={
                "effort": effort,
                "format": {"type": "json_schema", "schema": schema},
            },
            # If the model declines, the API retries on a suitable fallback model.
            betas=["server-side-fallback-2026-07-01"],
            fallbacks="default",
        )
    except anthropic.AuthenticationError as e:
        log.error("AI authentication failed: %s", e)
        raise AIServiceError("AI service is not configured correctly.", 503) from e
    except anthropic.RateLimitError as e:
        raise AIServiceError("AI service is busy. Try again shortly.", 503) from e
    except anthropic.BadRequestError as e:
        log.error("AI bad request: %s", e.message)
        raise AIServiceError("AI request was rejected.", 502) from e
    except anthropic.APIStatusError as e:
        log.error("AI API error %s: %s", e.status_code, e.message)
        raise AIServiceError("AI service error.", 502) from e
    except anthropic.APIConnectionError as e:
        raise AIServiceError("Could not reach the AI service.", 503) from e
    except TypeError as e:
        # Raised by the SDK when no credentials can be resolved at all.
        log.error("AI client misconfigured: %s", e)
        raise AIServiceError("AI service is not configured (no API key).", 503) from e

    if response.stop_reason == "refusal":
        raise AIServiceError("The AI declined to process this request.", 422)
    if response.stop_reason == "max_tokens":
        raise AIServiceError("The request is too large to process in one go.", 422)

    text = next((b.text for b in response.content if b.type == "text"), None)
    if text is None:
        raise AIServiceError("AI returned no content.")
    try:
        data = json.loads(text)
    except json.JSONDecodeError as e:
        log.error("AI returned invalid JSON: %s", e)
        raise AIServiceError("AI returned malformed data.") from e
    if not isinstance(data, dict):
        raise AIServiceError("AI returned malformed data.")
    return data
