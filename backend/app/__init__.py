import logging
from typing import Optional

from dotenv import load_dotenv
from flask import Flask, jsonify

from app.config import Config
from app.services.assistant import Assistant
from app.services.extractor import Extractor


def create_app(
    config: Optional[Config] = None,
    extractor: Optional[Extractor] = None,
    assistant: Optional[Assistant] = None,
) -> Flask:
    load_dotenv()
    config = config or Config.from_env()

    app = Flask(__name__)
    app.config["APP"] = config
    # Cap request bodies. /api/ask carries up to 400 short records.
    app.config["MAX_CONTENT_LENGTH"] = 768 * 1024

    if extractor is None or assistant is None:
        from app.services.assistant import LLMAssistant
        from app.services.extractor import LLMExtractor
        from app.services.llm import make_llm

        llm = make_llm(config)
        extractor = extractor or LLMExtractor(llm)
        assistant = assistant or LLMAssistant(llm)
    logging.getLogger(__name__).info(
        "AI provider: %s (%s)", config.ai_provider,
        config.groq_model if config.ai_provider == "groq" else config.ai_model)
    app.config["EXTRACTOR"] = extractor
    app.config["ASSISTANT"] = assistant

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
