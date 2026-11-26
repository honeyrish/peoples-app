# Deploying People's App

## Backend (HTTPS required)

Release builds of the app only talk to `https://` backends, so the backend must run behind HTTPS.

1. **Generate an app token** (keep it secret):
   ```powershell
   py -c "import secrets; print(secrets.token_urlsafe(32))"
   ```
2. **Set environment variables** on the host. Never commit them.
   - `APP_ENV=production`
   - `AI_PROVIDER=groq` plus `GROQ_API_KEY` (or `anthropic` plus `ANTHROPIC_API_KEY`)
   - `APP_CLIENT_TOKEN=<token from step 1>`
   - Optional: `RATE_LIMIT_PER_MINUTE` (default 30, per app token)
   - Voice notes: `GROQ_API_KEY` is required even when `AI_PROVIDER=anthropic`, because transcription uses Groq Whisper. Optional: `STT_MODEL` (default `whisper-large-v3-turbo`), `MAX_AUDIO_MB` (default 10).

   In production the server **refuses to start** if the token is shorter than 24 characters, the provider key is missing, or rate limiting is off.
3. **Run it** in one of these ways:
   - **Docker** (any container host with HTTPS, e.g. Render, Fly.io, Railway, Cloud Run):
     ```powershell
     docker build -t peoples-app-backend backend
     docker run -p 8000:8000 --env-file backend/.env peoples-app-backend
     ```
   - **Directly:** `python serve.py` (waitress on `PORT`, default 8000), behind a reverse proxy such as Caddy (`your.domain { reverse_proxy 127.0.0.1:8000 }`) that provides HTTPS automatically.

   `TRUST_PROXY` defaults to on in production, so client IPs are read from the proxy's `X-Forwarded-*` headers.
4. **In the app:** open Settings → AI backend, then set the `https://` URL and the same app token.

What the backend does and doesn't keep:
- Note content is never logged; errors log only status codes and field locations.
- Responses are sent with `Cache-Control: no-store`.
- It stores no data.
- The rate limiter is in-process, so it suits a single instance. If you run several, use a shared store such as Redis.

## Android release signing

1. Create an upload key once, and back it up safely; losing it blocks future updates:
   ```powershell
   & "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkey -v -keystore mobile\android\upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Create `mobile/android/key.properties`. It's git-ignored, as are `*.jks` files.
   ```
   storeFile=upload-keystore.jks
   storePassword=...
   keyAlias=upload
   keyPassword=...
   ```
3. Build with `flutter build appbundle --release`. Without `key.properties`, release builds fall back to the debug key, which is fine for testing but rejected by the Play Store.

Notifications in release builds use the monochrome `ic_stat_notify` icon. `res/raw/keep.xml` keeps it from being removed when the release build shrinks unused resources; this has been verified on an emulator.
