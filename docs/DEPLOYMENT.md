# Deploying People's App

## Quickest route: Render free plan

The repository contains a Render Blueprint (`render.yaml`). It runs the backend's Docker image on Render's free plan with HTTPS.

1. **Put the code on GitHub.** Create an empty **private** repository at github.com/new, then from the project folder:
   ```powershell
   git remote add origin https://github.com/<you>/<repo>.git
   git push -u origin main
   ```
   `.env` (your Groq key) is git-ignored and is never pushed.
2. **Create the service.** Sign in at dashboard.render.com with GitHub, then New > Blueprint, pick the repository and Apply.
   - It asks for `GROQ_API_KEY`: paste your key from console.groq.com/keys.
   - It generates `APP_CLIENT_TOKEN` for you.
3. **Wait for the deploy**, then open `https://<service>.onrender.com/api/health`. It should show `{"status":"ok"}`.
4. **Connect the app** in one of two ways:
   - In the app: Settings > AI backend, enter the `https://...onrender.com` URL and the `APP_CLIENT_TOKEN` (Render > your service > Environment).
   - Or build the APK with both baked in (see "Android APK" below), so it works straight after installing.

Free services sleep after about 15 idle minutes. The app pings the backend when it opens or returns to the foreground, but the first AI request after a long break can still take up to a minute.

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
   - Voice notes: `GROQ_API_KEY` is required even when `AI_PROVIDER=anthropic`, because transcription uses Groq Whisper. Optional: `STT_MODEL` (default `whisper-large-v3-turbo`), `MAX_AUDIO_MB` (default 25, the Groq limit).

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

## Android APK

The APK contains the whole app: all packages and the Flutter runtime, for every phone CPU type (arm64, arm32, x86_64). The phone downloads nothing extra. The AI runs on your backend, so the APK holds no AI keys.

```powershell
cd mobile
flutter build apk --release --dart-define=BACKEND_URL=https://<service>.onrender.com --dart-define=APP_TOKEN=<APP_CLIENT_TOKEN>
```

The output is `mobile/build/app/outputs/flutter-apk/app-release.apk` (about 55 MB). Copy it to the phone and open it. Android asks you to allow installs from that source once.

- Both `--dart-define`s are optional. Without them, enter the URL and token in Settings > AI backend.
- A token built into the APK can be read by anyone who has the file. That would let them use your backend, which is rate-limited to `RATE_LIMIT_PER_MINUTE`. Don't share an APK built with `APP_TOKEN`. If one leaks, change `APP_CLIENT_TOKEN` on Render and rebuild.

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
