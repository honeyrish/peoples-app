# People's App — Implementation Plan

Derived from [REQUIREMENTS.md](../REQUIREMENTS.md). Each milestone ends with something runnable and testable.

## Repository layout

```text
my-ai-app/
├── backend/                 Flask REST API (Python) — AI extraction, validation
│   ├── app/
│   │   ├── __init__.py      create_app() factory
│   │   ├── config.py        env-driven settings (API keys stay server-side)
│   │   ├── schemas.py       Pydantic request/response models + validation
│   │   ├── routes.py        /api/health, /api/extract
│   │   └── services/
│   │       ├── extractor.py Claude-backed + fake extractors
│   │       └── validation.py date normalisation, "no invented dates" rules
│   ├── tests/               pytest suite (no network; uses fake extractor)
│   ├── requirements.txt
│   └── run.py
├── mobile/                  Flutter app (Dart)
│   ├── pubspec.yaml
│   └── lib/
│       ├── main.dart / app.dart      bootstrap + bottom navigation shell
│       ├── data/                     SQLite schema (sqflite) + repositories
│       ├── models/                   Person, Conversation, Memory, Commitment, ...
│       ├── services/                 backend API client, follow-up scheduler
│       └── screens/                  Home, People, Profile, forms, AI review, ...
└── docs/
```

## Milestones

### M0 — Foundations (done in this pass)
- Project skeletons for `backend/` and `mobile/`.
- SQLite schema for all six entities (Person, Conversation, Memory, Commitment, ImportantDate, Reminder) with foreign keys and `ON DELETE CASCADE`.
- Flask app factory, config, health endpoint, error handling.

### M1 — Phase 1: People & Dashboard (started in this pass)
- Bottom navigation: Home · People · Promises · Search · Settings.
- People list with search + category filter; add / edit / delete person.
- Person profile: contact details, quick actions (call / SMS / email / WhatsApp), memories, conversations, commitments.
- Home dashboard: overdue + pending commitments, people due for follow-up, recently added.

### M2 — Phase 2: Conversations, Memories, Timeline (built)
- Add conversation (manual or AI), edit and delete conversations.
- Memories screen (all or per person): search, "important only" filter, edit (content, category, importance), delete, view source note.
- Person timeline (`services/timeline.dart`, unit-tested) merging conversations, memories, promises made/kept, follow-up history and important dates. Records from a conversation are folded into that conversation's entry.
- Follow-up history: DB v2 adds a `follow_up_event` table. "Mark contacted", snooze and reschedule are logged there.

### M3 — Phase 3: Commitments (built)
- Full promise form: person, description, due date + optional time, priority, status, notes (DB v2 adds `commitment.notes`).
- Promises tab with filters: Pending, Overdue, Upcoming, Snoozed, Completed. Tap a promise to edit it.
- Complete, snooze, reschedule, cancel and delete from any promise row.

### Schema migrations
`AppDatabase.migrations` is an append-only list. New installs run v1 plus all migrations; upgrades run only the missing ones.

### M4 — Phase 4: Follow-ups, Important Dates, Notifications (built, verified on emulator)
- `services/reminder_planner.dart` (unit-tested) computes which reminders *should* exist: follow-ups at their time, promises at their due time (or the reminder time for date-only), important dates on the day plus an optional heads-up. Overdue items remind once. Keys encode the occurrence, so edits replace reminders and delivered ones aren't re-sent.
- `services/notifications.dart` reconciles the `reminder` table and Android's scheduled notifications with that plan after every data change (debounced). Row id = notification id. Orphaned OS notifications are cancelled.
- Notification actions: promises → Mark done / Snooze 1 day; follow-ups → Contacted / Snooze 1 day. Tapping a notification opens the person or the promise.
- Settings: notifications on/off (with Android 13+ permission), reminder time, important-date heads-up, availability window (days and hours). Changing availability recalculates follow-up dates.
- Inexact alarms (no exact-alarm permission): reminders can arrive a few minutes late. On the emulator one was delivered about 1 minute after its due time.

Original plan:
- Follow-up scheduler (`services/follow_up.dart`): next date = last contact + frequency, moved forward to the next preferred weekday/time and inside availability windows. Recalculated when preferences change.
- Important dates CRUD with recurring yearly events (built: add/edit/delete from the profile; still needs reminders).
- `flutter_local_notifications` + `timezone` for exact scheduling; one Reminder row per notification, keyed by `notification_identifier` to avoid duplicates; reschedule on edit; snooze/complete actions.

### M5 — Phase 5: AI Extraction (backend built in this pass)
- `POST /api/extract` → Claude (`claude-opus-5-5`) with a strict JSON schema output.
- Server-side validation: ISO date normalisation, drop dates not grounded in the note, dedupe, length caps.
- Flutter AI Review screen: edit / tick / untick each suggestion, save only confirmed items, linked to the source conversation.

### M6a — Natural-language search / AI assistant (built)
- **App** (`services/assistant_context.dart`, unit-tested): builds compact records with short refs (`p3`, `m12`, `c4`, `v7`, `d2`) from people, memories, promises, conversations and dates. If there are more than 300, it keeps the most relevant: people named in the question first, then keyword overlap.
- **Backend** `POST /api/ask` (`services/assistant.py`): Claude answers only from those records and cites refs for every fact. `ground_answer` drops facts citing refs that weren't sent and reports how many were dropped. Suggestions come back separately.
- **UI:** Search tab → "Ask AI". The answer has a "From your records" section, where each fact links to its record, and a separate "Suggestions" section labelled as AI-generated. Example questions come from the spec.
- **Shared helper:** `services/claude.py` holds the common Claude call (structured output, refusal fallback, error mapping) for both `/api/extract` and `/api/ask`. A missing API key now returns a clear 503 instead of a 500.
- **Privacy:** asking sends the relevant records to the backend for that one answer, and the UI says so. The backend stores nothing.

### Ship-readiness (built)
- **Reminders:**
  - An opt-in "Exact reminder times" setting (Android "Alarms & reminders" permission), with automatic fallback to inexact delivery when it isn't granted or is revoked.
  - Reminders are re-registered on every launch and resume, which recovers alarms after Force stop or vendor killing.
  - A "Reminders not arriving?" help screen.
- **Backup:** Settings → Export / Restore uses a versioned JSON file (`services/backup.dart`, unit-tested). Imports are validated and applied atomically. Reminders are rebuilt afterwards, and the app token is never exported.
- **Release builds:**
  - A kept monochrome notification icon.
  - Upload-key signing via `key.properties`.
  - The app refuses `http://` backend URLs.
- **Backend:** `APP_ENV=production` (fail-fast checks, required token, rate limit, waitress, Docker). See `docs/DEPLOYMENT.md`.
- **Devices:** tested on Android 16 (API 36) and Android 10 (API 29) emulators. The iOS project and notification setup (permissions, action categories) exist but are **untested** (they need macOS and Xcode).

### Phase 6: App lock and voice notes (built)
- **App lock** (`services/app_lock.dart`, `widgets/lock_screen.dart`):
  - Uses the phone's own biometrics, PIN or pattern via `local_auth`; the app stores no PIN of its own.
  - Locks on launch, and after the chosen time away (immediately, 1 or 5 minutes).
  - Turning the lock on or off requires authenticating.
  - It switches itself off if the phone has no screen lock, so you're never locked out.
  - While on, the window has FLAG_SECURE (hidden in Recent apps, no screenshots) and reminder notifications are `secret` on the lock screen.
  - Lock settings are never included in backups.
- **Voice notes** (`widgets/voice_note_button.dart`, `POST /api/transcribe`):
  - Records 16 kHz mono AAC (max 5 minutes). Groq Whisper (`whisper-large-v3-turbo`) transcribes it, using contact names as a spelling hint.
  - The text is appended to the note for review, and the recording is deleted.
  - Whisper hallucinates on silence ("Thank you.", "Outro Music", or echoing the hint). The app skips uploads whose measured level is clearly silent, and the backend drops transcripts that are only a known hallucination or a piece of the hint.

### Phase 6: Follow-up suggestions, encrypted and cloud backup (built)
- **AI follow-up suggestions** (`POST /api/suggest-follow-up`, `services/advisor.py`, `services/follow_up_advice.dart`, `widgets/follow_up_advice_sheet.dart`):
  - The app sends the person's schedule (frequency, last contact, availability) and their open promises, upcoming dates, recent conversations and memories, each with a ref.
  - The model returns a date, a reason, talking points and a draft message. The prompt lists the next four weeks with weekday names, so the model doesn't miscalculate weekdays.
  - The backend keeps only talking points that cite real refs. It moves past dates to today and drops dates more than 180 days ahead.
  - The app moves the date to the person's preferred time inside the availability window. Nothing changes until the user taps "Use this date".
- **Encrypted backups** (`services/backup_crypto.dart`):
  - AES-256-GCM, with the key derived by PBKDF2-HMAC-SHA256 (600,000 iterations, random salt). On Android the derivation uses the platform's own implementation on a worker thread (MainActivity `peoples_app/crypto`); elsewhere it runs in pure Dart in an isolate.
  - A wrong password or a changed file is detected. Headers that would weaken the key derivation are refused.
- **Cloud backup:**
  - Export can share the file through the system share sheet (Google Drive, Gmail, ...).
  - Android Auto Backup is set up to include only the database (`res/xml/backup_rules.xml`, `data_extraction_rules.xml`). The cache, shared copies and voice recordings are never included.
  - Verified on the emulator: back up, wipe the app's data, restore. The data came back and reminders were re-registered.
  - The notification-permission prompt is tracked per install (a marker in the cache folder), so a restored phone still asks.
- **Hosting:** `render.yaml` sets up the backend on Render's free plan. The app wakes a sleeping backend on launch and resume. `--dart-define=BACKEND_URL / APP_TOKEN` set build-time defaults.

### Phase 7: Engagement features (built)
- **Backend** (`services/insights.py`):
  - `/api/brief`, `/api/ideas` and `/api/briefing` keep only output that cites refs which were sent.
  - `/api/label-speakers` returns `reliable: false` when the labelled turns drop or add more than 10% of the transcript's words, and the app then keeps the plain transcript.
  - Extraction understands Hindi and Hinglish.
  - Today, tomorrow, weekday names and "this/next <weekday>" are resolved on the server (`resolve_relative`), so they never rely on the model's date arithmetic.
- **On the phone, no AI** (all unit-tested):
  - `insights_local.dart`: relationship health, the monthly recap and the weekly streak.
  - `daily_briefing.dart`: the briefing items. The next 3 mornings are scheduled as notifications (id range 2,000,000+) and rebuilt on every sync.
  - `call_history.dart`: call matching on the last 10 digits of the number. It uses a MainActivity channel that needs READ_CALL_LOG only.
- **Widget:** `PeopleWidgetProvider` plus `home_widget`, updated on every sync. It shows only a count while app lock is on.
- **Other:**
  - Contacts import (`flutter_contacts`, read-only).
  - Photo-to-text (`google_mlkit_text_recognition`, Latin plus Devanagari, on the device).
  - WhatsApp/SMS send buttons.
  - Theme mode and accent colour (`appearance.dart`).
  - App icon (`assets/icon`, generated with `flutter_launcher_icons`).

### Not built
- Direct Google Drive sign-in from the app. It would need a Google Cloud OAuth project; sharing the file and Android Auto Backup cover cloud backup without one.
- iOS builds and testing (need macOS and Xcode).

## Key design decisions
- **Local-first.** SQLite on device is the source of truth; the backend is stateless and stores nothing.
- **AI never writes directly.** The backend returns suggestions; only the review screen writes to SQLite after user confirmation.
- **No invented dates.** The model is told to return `null` when no date is stated; the backend also rejects malformed dates and dates it cannot resolve.
- **Secrets on the server.** `ANTHROPIC_API_KEY` lives only in `backend/.env`. The app optionally authenticates to the backend with a shared `APP_CLIENT_TOKEN`.
- **Testability.** Extractor is an interface; tests inject a fake so the suite runs offline.

## Getting started

Backend:
```powershell
cd backend
py -m venv .venv
.\.venv\Scripts\pip install -r requirements.txt
copy .env.example .env   # then set ANTHROPIC_API_KEY
.\.venv\Scripts\python run.py
```

Mobile (requires the Flutter SDK):
```powershell
cd mobile
flutter create . --platforms=android --project-name peoples_app
flutter pub get
flutter run
```
`flutter create .` only generates the missing platform folders; it does not overwrite `lib/` or `pubspec.yaml`. On the Android emulator the backend is reachable at `http://10.0.2.2:5000`.
