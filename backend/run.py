from app import create_app

app = create_app()

if __name__ == "__main__":
    # 0.0.0.0 so the Android emulator / a phone on the LAN can reach it.
    # Use a production WSGI server (e.g. waitress/gunicorn) behind HTTPS when deploying.
    app.run(host="0.0.0.0", port=5000, debug=False)
