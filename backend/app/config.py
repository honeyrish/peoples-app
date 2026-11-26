import os
from dataclasses import dataclass

PROVIDERS = ("anthropic", "groq")


@dataclass(frozen=True)
class Config:
    # Which AI provider to use: "anthropic" (Claude) or "groq".
    ai_provider: str = "anthropic"
    # Claude model (used when ai_provider == "anthropic").
    ai_model: str = "claude-opus-5-5"
    # Groq model (used when ai_provider == "groq"); must support strict JSON schema.
    groq_model: str = "openai/gpt-oss-120b"
    app_client_token: str = ""
    max_note_chars: int = 8000

    @classmethod
    def from_env(cls) -> "Config":
        provider = os.getenv("AI_PROVIDER", cls.ai_provider).strip().lower()
        if provider not in PROVIDERS:
            raise ValueError(f"AI_PROVIDER must be one of {PROVIDERS}, got {provider!r}")
        return cls(
            ai_provider=provider,
            ai_model=os.getenv("AI_MODEL", cls.ai_model),
            groq_model=os.getenv("GROQ_MODEL", cls.groq_model),
            app_client_token=os.getenv("APP_CLIENT_TOKEN", ""),
            max_note_chars=int(os.getenv("MAX_NOTE_CHARS", cls.max_note_chars)),
        )
