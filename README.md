# People's App

AI-assisted Personal Relationship Manager. Spec: [REQUIREMENTS.md](REQUIREMENTS.md) · Roadmap: [docs/IMPLEMENTATION_PLAN.md](docs/IMPLEMENTATION_PLAN.md)

- `backend/`: Flask API that turns free-text conversation notes into suggested memories, promises and dates using Claude. It's stateless, and the API key stays on the server.
- `mobile/`: Flutter app with local SQLite storage. It covers people, profiles, the dashboard, promises, search, conversation notes and AI review.

## Backend

```powershell
cd backend
py -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
copy .env.example .env        # pick AI_PROVIDER and set its key (see below)
.\.venv\Scripts\python -m pytest -q
.\.venv\Scripts\python run.py # http://localhost:5000/api/health
```

**AI provider** (set in `backend/.env`):

| `AI_PROVIDER` | Key | Default model | Notes |
|---|---|---|---|
| `groq` | `GROQ_API_KEY` from console.groq.com/keys | `openai/gpt-oss-120b` (`GROQ_MODEL`) | Free tier (about 30 requests/min, 1,000/day) |
| `anthropic` | `ANTHROPIC_API_KEY` from platform.claude.com | `claude-opus-5-5` (`AI_MODEL`) | Paid per token |

`POST /api/extract`: suggests memories, promises and dates from a note.
```json
{ "note": "Met Rahul today...", "reference_date": "2026-11-26",
  "person_name": "Rahul", "known_people": [{"id": 1, "name": "Rahul Sharma"}] }
```

`POST /api/suggest-follow-up`: suggests when to contact one person next, why, and what to bring up. Every talking point cites the records it came from.

`POST /api/brief`, `/api/ideas`, `/api/briefing`, `/api/label-speakers`: the meeting brief, gift ideas, the briefing summary and call speaker labels. Each one is checked against the records it was sent.

`POST /api/ask`: answers a question using only the records sent. Every fact cites its refs.
```json
{ "question": "Who is learning Kotlin?", "today": "2026-11-26",
  "records": [{"ref": "m4", "kind": "memory", "person": "Rahul Sharma", "text": "Learning Kotlin"}] }
```

## Mobile

Requires the [Flutter SDK](https://docs.flutter.dev/get-started/install) (tested with 3.50.1, installed at `%USERPROFILE%\dev\flutter`). Running on a device or emulator also needs Android Studio / the Android SDK.

```powershell
cd mobile
flutter pub get
flutter analyze
flutter test
flutter run
```

On the Android emulator the default backend URL `http://10.0.2.2:5000` reaches your PC. To use a real phone, change it in **Settings** to your PC's LAN IP.

Plain HTTP is allowed in **debug builds only** (`android/app/src/debug/AndroidManifest.xml`). Release builds need an HTTPS backend. [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) covers free hosting on Render and building the installable APK.

- **Backup:**
  - Settings → Export all data saves a backup file, or shares it to Google Drive, Gmail and so on. Protect it with a password: the app encrypts the file with AES-256-GCM, using a key derived from your password. Without the password nobody can open it, not even you, so don't lose it.
  - Settings → Restore from backup opens both encrypted and plain backups.
  - Android also backs up the app's database to your Google account automatically, encrypted with your screen lock. It's restored when you reinstall the app or set up a new phone.
- **AI follow-up suggestions:** on a person's profile, tap "Suggest with AI". It proposes when to get in touch, explains why, lists things to bring up (each from your own records) and drafts a message. "Use this date" sets the next follow-up, fitted to your availability.
- **App lock:** Settings → App lock. Unlock with fingerprint, face or the phone's screen lock. It needs a screen lock set up on the phone.
- **Voice notes:** on the note screen, tap "Record a voice note". The recording is transcribed by the backend (Groq Whisper, needs `GROQ_API_KEY`) into the note box for you to review, then deleted.
- **Daily briefing:** each morning (Settings → Daily briefing), a notification lists who and what needs you today. Tap it, or "Your day" on Home, for the list and an optional AI summary.
- **Relationship health:** coloured rings on people (green: in touch, amber: drifting, red: needs attention), a score on profiles, and a "Needs attention" list on Home.
- **Before you meet / Gift & plan ideas:** buttons on a profile. The AI uses only your saved records.
- **Your month:** a recap of promises kept, people contacted, reconnections and your weekly streak, shareable as an image (it contains no names).
- **Calls & contacts:** "Import from contacts" on the People tab. Settings → Phone calls (optional) reads your call history on the phone to show recent calls with your people on Home and count them as contact. Imported call recordings get best-guess "You:" and name labels.
- **Photo to note:** "Scan a photo or screenshot" on the note screen reads the text on the phone (ML Kit, English and Hindi), then "Analyze with AI" picks out the details.
- **Send drafts:** AI-drafted messages have WhatsApp and SMS buttons that open the chat with the text filled in.
- **Languages, themes and widget:** notes and voice in English, Hindi or Hinglish; light, dark or system theme with five accent colours; a home-screen widget showing today's items (only a count while app lock is on).
- **Design and guidance:** Poppins headings, gradient headers, card layouts and coloured avatars. A welcome tour on first launch and a one-time tip on each main screen, which you can turn off or replay in Settings → Help & tips.
- **Relationship graph:** on a profile, tap the health ring, then **Show more**, or use **Health graph**. It shows the health score over 90 days, interactions per week, the usual and longest gaps, and promises kept.
- **iOS:** the `ios/` project and notification setup are included, but building and testing them needs a Mac with Xcode (`flutter build ios`). They're untested.
