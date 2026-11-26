"""Production entry point: serves the app with waitress (works on Windows,
macOS and Linux; Flask's built-in server is for development only).

Run it behind something that provides HTTPS (a hosting platform, or a reverse
proxy such as Caddy/nginx). See docs/DEPLOYMENT.md.
"""

import logging
import os

from waitress import serve

from app import create_app

if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    app = create_app()
    host = os.getenv("HOST", "0.0.0.0")
    port = int(os.getenv("PORT", "8000"))
    logging.getLogger("serve").info("Serving on %s:%s (APP_ENV=%s)", host, port,
                                    app.config["APP"].app_env)
    serve(app, host=host, port=port, threads=int(os.getenv("THREADS", "8")))
