import os
from dataclasses import dataclass

PROVIDERS = ("anthropic", "groq")
ENVIRONMENTS = ("development", "production")
MIN_TOKEN_LENGTH = 24
TEXT_BODY_LIMIT = 768 * 1024  # JSON endpoints; /api/ask carries up to 400 short records


def _bool(name: str, default: bool) -> bool:
    raw = os.getenv(name)
    return default if raw is None else raw.strip().lower() in ("1", "true", "yes", "on")


@dataclass(frozen=True)
class Config:
    # "development" (local) or "production" (deployed; enforces safe settings).
    app_env: str = "development"
    # Which AI provider to use: "anthropic" (Claude) or "groq".
    ai_provider: str = "anthropic"
    # Claude model (used when ai_provider == "anthropic").
    ai_model: str = "claude-opus-5-5"
    # Groq model (used when ai_provider == "groq"); must support strict JSON schema.
    groq_model: str = "openai/gpt-oss-120b"
    # Speech-to-text model for voice notes (always Groq; needs GROQ_API_KEY).
    stt_model: str = "whisper-large-v3-turbo"
    max_audio_mb: int = 25  # Groq Whisper accepts up to 25 MB
    app_client_token: str = ""
    max_note_chars: int = 8000
    # AI requests allowed per client per minute (0 disables). Protects your
    # provider quota/bill if the token leaks or the app misbehaves.
    rate_limit_per_minute: int = 30
    # Set when running behind a reverse proxy / platform that terminates HTTPS,
    # so client IPs and the request scheme are read from X-Forwarded-* headers.
    trust_proxy: bool = False

    @property
    def is_production(self) -> bool:
        return self.app_env == "production"

    @classmethod
    def from_env(cls) -> "Config":
        provider = os.getenv("AI_PROVIDER", cls.ai_provider).strip().lower()
        if provider not in PROVIDERS:
            raise ValueError(f"AI_PROVIDER must be one of {PROVIDERS}, got {provider!r}")
        env = os.getenv("APP_ENV", cls.app_env).strip().lower()
        if env not in ENVIRONMENTS:
            raise ValueError(f"APP_ENV must be one of {ENVIRONMENTS}, got {env!r}")
        return cls(
            app_env=env,
            ai_provider=provider,
            ai_model=os.getenv("AI_MODEL", cls.ai_model),
            groq_model=os.getenv("GROQ_MODEL", cls.groq_model),
            stt_model=os.getenv("STT_MODEL", cls.stt_model),
            max_audio_mb=int(os.getenv("MAX_AUDIO_MB", cls.max_audio_mb)),
            app_client_token=os.getenv("APP_CLIENT_TOKEN", ""),
            max_note_chars=int(os.getenv("MAX_NOTE_CHARS", cls.max_note_chars)),
            rate_limit_per_minute=int(os.getenv("RATE_LIMIT_PER_MINUTE", cls.rate_limit_per_minute)),
            trust_proxy=_bool("TRUST_PROXY", env == "production"),
        )

    def production_problems(self) -> list[str]:
        """Settings that make a deployed backend unsafe. Empty when fine."""
        problems = []
        if len(self.app_client_token) < MIN_TOKEN_LENGTH:
            problems.append(
                f"APP_CLIENT_TOKEN must be set to a random value of at least {MIN_TOKEN_LENGTH} "
                "characters (anyone who can reach the server could otherwise spend your AI quota)."
            )
        key_var = "GROQ_API_KEY" if self.ai_provider == "groq" else "ANTHROPIC_API_KEY"
        if not os.getenv(key_var):
            problems.append(f"{key_var} is not set for AI_PROVIDER={self.ai_provider}.")
        if self.rate_limit_per_minute <= 0:
            problems.append("RATE_LIMIT_PER_MINUTE must be greater than 0 in production.")
        return problems
