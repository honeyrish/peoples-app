import logging
from typing import Optional

from dotenv import load_dotenv
from flask import Flask, jsonify
from werkzeug.middleware.proxy_fix import ProxyFix

from app.config import Config
from app.ratelimit import RateLimiter
from app.services.advisor import Advisor
from app.services.assistant import Assistant
from app.services.insights import Insights
from app.services.extractor import Extractor
from app.services.transcriber import GroqTranscriber, Transcriber


def create_app(
    config: Optional[Config] = None,
    extractor: Optional[Extractor] = None,
    assistant: Optional[Assistant] = None,
    transcriber: Optional[Transcriber] = None,
    advisor: Optional[Advisor] = None,
    insights: Optional[Insights] = None,
) -> Flask:
    if config is None:
        # Only read .env when configuring from the environment; an explicit
        # Config (tests) must not pick up the developer's real secrets.
        load_dotenv()
        config = Config.from_env()
    if config.is_production:
        problems = config.production_problems()
        if problems:
            # Fail fast: an unsafe deployment should not start at all.
            raise RuntimeError("Refusing to start in production:\n- " + "\n- ".join(problems))

    app = Flask(__name__)
    app.config["APP"] = config
    app.config["RATE_LIMITER"] = RateLimiter(config.rate_limit_per_minute)
    # Hard cap for any body (voice notes); text endpoints are held to
    # TEXT_BODY_LIMIT in routes.py.
    app.config["MAX_CONTENT_LENGTH"] = config.max_audio_mb * 1024 * 1024 + 64 * 1024
    if config.trust_proxy:
        # Behind an HTTPS-terminating proxy: trust one hop of X-Forwarded-*.
        app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1)

    @app.after_request
    def security_headers(response):
        response.headers.setdefault("X-Content-Type-Options", "nosniff")
        response.headers.setdefault("Cache-Control", "no-store")  # answers contain personal data
        if config.is_production:
            response.headers.setdefault("Strict-Transport-Security", "max-age=31536000")
        return response

    if extractor is None or assistant is None or advisor is None or insights is None:
        from app.services.advisor import LLMAdvisor
        from app.services.assistant import LLMAssistant
        from app.services.extractor import LLMExtractor
        from app.services.llm import make_llm

        llm = make_llm(config)
        extractor = extractor or LLMExtractor(llm)
        assistant = assistant or LLMAssistant(llm)
        advisor = advisor or LLMAdvisor(llm)
        from app.services.insights import LLMInsights

        insights = insights or LLMInsights(llm)
    logging.getLogger(__name__).info(
        "AI provider: %s (%s)", config.ai_provider,
        config.groq_model if config.ai_provider == "groq" else config.ai_model)
    app.config["EXTRACTOR"] = extractor
    app.config["ASSISTANT"] = assistant
    app.config["ADVISOR"] = advisor
    app.config["INSIGHTS"] = insights
    app.config["TRANSCRIBER"] = transcriber or GroqTranscriber(config.stt_model)

    from app.routes import api

    app.register_blueprint(api)

    @app.errorhandler(404)
    def not_found(_):
        return jsonify({"error": "Not found"}), 404

    @app.errorhandler(405)
    def method_not_allowed(_):
        return jsonify({"error": "Method not allowed"}), 405

    @app.errorhandler(413)
    def too_large(_):
        return jsonify({"error": "Request too large"}), 413

    @app.errorhandler(500)
    def server_error(_):
        return jsonify({"error": "Internal server error"}), 500

    logging.basicConfig(level=logging.INFO)
    return app
