import pytest

from app import create_app
from app.config import Config
from app.ratelimit import RateLimiter
from app.services.assistant import FakeAssistant
from app.services.extractor import FakeExtractor

GOOD_TOKEN = "x" * 32
ANSWER = {"answer": "", "facts": [], "suggestions": []}


def make(config: Config):
    app = create_app(config, extractor=FakeExtractor({}), assistant=FakeAssistant(ANSWER))
    app.testing = True
    return app.test_client()


def prod(**kw) -> Config:
    base = dict(app_env="production", ai_provider="groq", app_client_token=GOOD_TOKEN)
    base.update(kw)
    return Config(**base)


def ask_body():
    return {"question": "q", "today": "2026-11-27",
            "records": [{"ref": "m1", "kind": "memory", "text": "t"}]}


def test_production_refuses_to_start_without_token_or_key(monkeypatch):
    monkeypatch.delenv("GROQ_API_KEY", raising=False)
    with pytest.raises(RuntimeError) as e:
        make(prod(app_client_token="short"))
    msg = str(e.value)
    assert "APP_CLIENT_TOKEN" in msg and "GROQ_API_KEY" in msg


def test_production_refuses_to_start_with_rate_limit_disabled(monkeypatch):
    monkeypatch.setenv("GROQ_API_KEY", "gsk_test")
    with pytest.raises(RuntimeError, match="RATE_LIMIT_PER_MINUTE"):
        make(prod(rate_limit_per_minute=0))


def test_production_starts_with_safe_settings(monkeypatch):
    monkeypatch.setenv("GROQ_API_KEY", "gsk_test")
    client = make(prod())
    res = client.get("/api/health")
    assert res.status_code == 200
    assert res.headers["Strict-Transport-Security"].startswith("max-age=")
    assert res.headers["Cache-Control"] == "no-store"
    # Token is enforced on AI endpoints.
    assert client.post("/api/ask", json=ask_body()).status_code == 401
    ok = client.post("/api/ask", json=ask_body(), headers={"X-App-Token": GOOD_TOKEN})
    assert ok.status_code == 200


def test_development_does_not_require_token():
    client = make(Config())
    assert client.post("/api/ask", json=ask_body()).status_code == 200
    assert "Strict-Transport-Security" not in client.get("/api/health").headers


def test_rate_limit_returns_429_with_retry_after():
    client = make(Config(rate_limit_per_minute=2))
    assert client.post("/api/ask", json=ask_body()).status_code == 200
    assert client.post("/api/ask", json=ask_body()).status_code == 200
    res = client.post("/api/ask", json=ask_body())
    assert res.status_code == 429
    assert 1 <= int(res.headers["Retry-After"]) <= 61
    # Health checks are never limited.
    assert client.get("/api/health").status_code == 200


def test_rate_limit_is_per_client():
    client = make(Config(rate_limit_per_minute=1, app_client_token=GOOD_TOKEN))
    a = {"X-App-Token": GOOD_TOKEN}
    assert client.post("/api/ask", json=ask_body(), headers=a).status_code == 200
    assert client.post("/api/ask", json=ask_body(), headers=a).status_code == 429


def test_rate_limiter_window_slides():
    t = [0.0]
    rl = RateLimiter(limit=2, window_seconds=60, clock=lambda: t[0])
    assert rl.check("a") == 0 and rl.check("a") == 0
    assert rl.check("a") == pytest.approx(60)
    assert rl.check("b") == 0  # other clients unaffected
    t[0] = 30
    assert rl.check("a") == pytest.approx(30)
    t[0] = 60
    assert rl.check("a") == 0  # oldest hit expired


def test_non_ascii_token_does_not_crash():
    client = make(Config(app_client_token=GOOD_TOKEN))
    res = client.post("/api/ask", json=ask_body(), headers={"X-App-Token": "tökén"})
    assert res.status_code == 401


def test_config_from_env_validates(monkeypatch):
    monkeypatch.setenv("APP_ENV", "staging")
    with pytest.raises(ValueError, match="APP_ENV"):
        Config.from_env()
    monkeypatch.setenv("APP_ENV", "production")
    monkeypatch.delenv("TRUST_PROXY", raising=False)
    assert Config.from_env().trust_proxy is True  # default on in production
