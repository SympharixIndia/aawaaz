# Aawaaz

**Every worker's voice, on record.**

Aawaaz is a **voice-first kiosk** for factory workers who may not read or write. A worker walks up,
is recognised by **face**, and simply **speaks** their request — leave, early exit, salary advance,
health, safety — in their own language (Hindi, Bengali, or English). The system understands it,
confirms it aloud, files it with a ticket number, and a manager sees and acts on it from one
prioritised dashboard. Replies are translated back and read aloud to the worker. No forms, no
screens to read, no buttons for the worker.

---

## Table of contents

1. [The problem](#1-the-problem)
2. [Quick start](#2-quick-start)
3. [What's in the box](#3-whats-in-the-box)
4. [Architecture](#4-architecture)
5. [Call flows](#5-call-flows) — raise a request, check status, manager actions
6. [Sarvam services & fallbacks](#6-sarvam-services--fallbacks)
7. [Features](#7-features)
8. [Run the app on a device](#8-run-the-app-on-a-device)
9. [API reference](#9-api-reference)
10. [Tech stack](#10-tech-stack)
11. [Project docs](#11-project-docs)
12. [Notes & limitations](#12-notes--limitations)

---

## 1. The problem

In many factories hundreds of workers depend on a single manager for everything, with no HR team
and no system. Requests get passed by word of mouth, forgotten, or lost in a crowded shift.
Workers who can't read or write forms, or who hesitate to ask, simply go without. Aawaaz removes
the barriers of **forms, screens, and language**: the worker only has to show up and speak.

---

## 2. Quick start

You need **Docker** (with Docker Compose). From the repository root, one command builds and starts
everything — the Java backend **and** the self-hosted face server, in a single container:

```bash
SARVAM_API_KEY=your_key docker compose up --build
```

- The API comes up on **http://localhost:8080** (in-memory DB, seeded with the manager and the
  categories). The first build is slow — it bakes in the face-recognition model.
- **The Sarvam key is optional but recommended.** Without it the app still runs — every Sarvam
  feature falls back (see [§6](#6-sarvam-services--fallbacks)) — but speech recognition, the smart
  voice, and translation are all powered by Sarvam, so the real experience needs the key.
- **Manager login:** `admin` / `admin123`.

Then run the **Flutter app** (the kiosk) pointed at this backend — see
[§8](#8-run-the-app-on-a-device). The voice + face kiosk is the Android app; opening
`http://localhost:8080` in a browser is a limited preview only.

---

## 3. What's in the box

| Part | Path | What it is |
|---|---|---|
| **Mobile app** | [`aawaaz-mobile/`](aawaaz-mobile) | Flutter app — the worker voice kiosk and the manager dashboard. |
| **Backend** | [`aawaaz-backend/`](aawaaz-backend) | Java / Spring Boot REST + WebSocket API; also relays to Sarvam so API keys stay server-side. |
| **Face server** | [`aawaaz-face/`](aawaaz-face) | Python (FastAPI) face-embedding service (InsightFace). Runs **inside the backend's container**. |

Supporting docs live alongside: [`DESIGN.md`](DESIGN.md), the `SPEC_V*.md` specs, and
[`FIX_PLAN.md`](FIX_PLAN.md) — see [§11](#11-project-docs).

---

## 4. Architecture

Two user-facing surfaces (the **worker kiosk** and the **manager area**) in one app, talking to one
backend. The backend is the only thing that holds secrets and talks to Sarvam.

```
┌──────────────────────── Flutter app (Android) ────────────────────────┐
│  Worker kiosk (voice-only, hands-free)      Manager area (login)       │
│   • camera + ML Kit face presence            • register workers (+face) │
│   • mic (stream / record)                    • dashboard (filters)      │
│   • speaks prompts                           • reply / resolve          │
└───────────────┬───────────────────────────────────────────────────────┘
                │  REST (http :8080)  +  WebSocket (/ws/stt)
                ▼
┌──────────────── Backend container (one image) ────────────────────────┐
│  Java / Spring Boot                                                    │
│   • auth, workers, requests, categories   • in-memory DB (H2)          │
│   • intent (rules + LLM), relays to Sarvam (key stays here)            │
│        │                                                               │
│        ├─▶ Python face server (localhost:8000, /embed, InsightFace)    │
│        └─▶ Sarvam APIs (STT, intent LLM, translate, TTS)  ──▶ internet │
└───────────────────────────────────────────────────────────────────────┘
```

- **On-device** (no network): camera & ML Kit face *presence* detection, yes/no detection.
- **Self-hosted**: the face server (1:N face match on embeddings) — inside the same container.
- **Sarvam (via the backend)**: speech-to-text, intent/category LLM, translation, text-to-speech.
- **Keys never leave the backend** — the app streams/relays through it.

---

## 5. Call flows

### 5.1 Worker raises a request (voice → ticket)

The kiosk is **hands-free**. A worker walks up and says *"I need 2 days of leave."*

```
1 Face appears ─ ML Kit (on-device) ─▶ POST /api/auth/face ─▶ face server /embed (1:N)
                                        └─▶ worker { name, language, employeeId }
2 Greet ─ Sarvam TTS (POST /api/tts) speaks "Namaste …, how can I help?" in their language
3 Listen ─ mic streams to the relay (WS /ws/stt) ─▶ Sarvam realtime STT (server-side VAD)
           └─▶ final transcript  (fallback: record ─▶ POST /api/stt ─▶ device STT)
4 Understand ─ POST /api/intent ─▶ rules decide intent instantly; Sarvam LLM adds the category
               └─▶ { RAISE_REQUEST, category: "leave" }
5 Confirm ─ TTS reads back what they said ─▶ listen for yes/no (on "no", re-ask)
6 File ─ POST /api/requests ─▶ save ticket; Sarvam translates the text to English for the manager
7 Acknowledge ─ TTS speaks the ticket number ─▶ brief result ─▶ reset for the next person
```

### 5.2 Worker checks a request's status (voice, by face)

Same start (face → greet → listen). The intent comes back `CHECK_STATUS`; because the worker is
already identified by face, there's **no ticket number to remember**:

```
• Look up ─ GET /api/requests?workerId={id}   (the worker's own requests, newest first)
• Speak a short summary + their most recent request and its outcome, in their language
• Show the full list on screen (category, colour-coded status, the manager's reply)
  └─ if the worker does say a number, GET /api/requests/{id} looks up just that one ticket
```

### 5.3 Manager registers a worker

Behind the manager login (a discreet entry on the kiosk; never a worker-facing button):

```
Manager login (admin/admin123) ─▶ Register worker
  • name, phone (+91 + 10 digits), language, live face photo
  ─▶ POST /api/workers ─▶ face server /embed → store embedding; auto-generate Employee ID (EMP0007)
  ─▶ shown back to the manager
```

### 5.4 Manager replies / resolves

```
Dashboard (GET /api/requests?date=…) ─ filter All / Pending / Resolved, each with a live count
  • cards show ticket #, worker name + Employee ID + phone, category, urgency, a colour-coded status
  • grouped by the local day (Asia/Kolkata), safety/health first
Open a card ─▶ add a comment + set status ─▶ PATCH /api/requests/{id}
  └─▶ the reply is translated into the worker's language (domain-aware, so "leave" = छुट्टी)
      and read aloud when the worker next checks status
  └─▶ (optional) Aawaaz phones the worker and plays the decision in their language — press 1 to hear it
```

### 5.5 Manager replies by voice (English)

An alternative to typing in the reply sheet — the manager speaks one utterance and reviews it:

```
Open a card ─▶ reply sheet ─▶ tap the mic ("Listening…")
  • Speak in English ─ e.g. "Approve the leave, come back Monday, mark it resolved"
  • STT (stream ─▶ batch ─▶ device) ─▶ transcript
  • POST /api/disposition ─▶ Sarvam LLM splits it into { comment, status }
       └─ no key / error ─▶ keyword rules for the status + the full transcript as the comment
  • Sheet pre-fills the comment + status ─▶ manager reviews / edits ─▶ Save (then as in 5.4)
```

Voice is **assistive, never autonomous** — the parsed reply and status are always shown for review
before Save, so a misheard word can't close a ticket on its own.

### Who does what / which Sarvam API

| Step | Runs on | Sarvam API |
|---|---|---|
| Face presence | Device (ML Kit) | — |
| Face match (1:N) | Backend → face server (self-hosted InsightFace) | — |
| Speech → text | App → relay → Sarvam (streaming; batch fallback) | `/speech-to-text-realtime` · `/speech-to-text` |
| Intent + category | Backend rules **+** Sarvam LLM | `/v1/chat/completions` |
| Spoken prompts | App → backend → Sarvam TTS (device TTS fallback) | `/text-to-speech` |
| Translate (worker ↔ manager) | Backend → Sarvam (reply uses the chat LLM, domain-aware) | `/translate` · `/v1/chat/completions` |
| Parse a manager's spoken reply → comment + status | Backend → Sarvam LLM (keyword fallback) | `/v1/chat/completions` |
| Yes/No detection | Device | — |
| Store / read tickets, Employee ID | Backend → in-memory DB | — |

---

## 6. Sarvam services & fallbacks

The Sarvam API key **stays server-side** (never shipped in the app) and is **optional** — every
feature degrades gracefully so the kiosk always works:

| Sarvam feature | How it's used | Fallback when the key/service is unavailable |
|---|---|---|
| **Streaming STT** (`saaras:v4`) | App streams mic audio to the backend WebSocket relay (`/ws/stt`); Sarvam's server-side VAD ends the turn and returns the transcript in near-real-time. | Batch STT (`POST /api/stt`, `saaras:v3`) → then the device's on-device recogniser. |
| **Intent + category** (`sarvam-105b`) | Backend keyword rules decide the intent instantly (status checks need no LLM); the LLM adds the category and cleans natural speech. | Keyword rules only; category falls back to on-device keyword matching. |
| **Translation** | Worker's request → English (`/translate`) for the manager; manager's reply → worker's language via the **chat LLM with a workplace/HR prompt** (so "leave" = holiday, not foliage). | Plain `/translate`; and if that's off too, the original text is stored/shown untranslated. |
| **Text-to-speech** (`bulbul`) | Spoken prompts are synthesised by Sarvam (`POST /api/tts`) and cached per prompt. | The device's own text-to-speech. |

---

## 7. Features

**Worker kiosk** (voice-only, no buttons)
- **Face login** — 1:N recognition; the kiosk greets the worker by name in their language.
- **Raise a request by voice** — speak naturally; the app confirms by voice before filing and
  speaks back a **ticket number** (and reassures the worker they don't need to remember it).
- **Automatic category + urgency** — Safety, Health, Early exit, Leave, Salary advance, Other
  (safety/health are high urgency).
- **Check status by face — no ticket number to remember** — the worker is already identified by
  face, so the kiosk reads back **their own requests**: a short spoken summary plus their most
  recent one, in their language, with the full list shown on screen.

**Manager area** (behind `admin` / `admin123`)
- **Register workers** — name, phone (`+91` + 10 digits), language, and a live face photo;
  an **Employee ID** (`EMP####`) is generated automatically.
- **Manage workers** — a searchable worker list; **edit** any detail (name, profession, language,
  phone, username, **reset PIN**, **re-capture face**), or **deactivate** a worker (they can no
  longer log in by face or PIN, while their request history is kept).
- **Dashboard** — the day's requests, **filterable** by All / Pending / Resolved (with counts),
  sorted by category priority (safety/health first), each card showing the worker's **Employee ID
  and phone**, a colour-coded status, category and urgency. Grouped by the local day.
- **Reply & resolve** — add a comment and move a request Open → In progress → Resolved; the comment
  is translated and read back to the worker.
- **Reply by voice (English)** — tap the mic in the reply sheet and speak the decision; Aawaaz
  transcribes it and extracts the **reply + status**, pre-filling the sheet for the manager to
  review and save (voice never saves on its own).
- **Automatic voice callback** — when a manager records a decision, Aawaaz **phones the worker**
  and, when they press 1, plays the decision in their own language. Optional (configured via the
  dialer env vars); a *"Worker called"* badge appears on the card.
- **Export to Excel & date-range reports** — download an `.xlsx` of the worker roster **+** tickets
  for any date range (two sheets tied by Employee ID — HRMS-friendly), and query tickets between two
  dates via the API. Shared straight from the dashboard via the OS share sheet.
- **Tune category priorities** — the dashboard re-sorts accordingly.

**Design** — a modern, branded UI in the **"Sunset"** palette (deep-blue → purple → coral), forced
light, with large tap targets and rounded, high-contrast controls for the factory floor.

**Languages:** Hindi (`hi-IN`), Bengali (`bn-IN`), Kannada (`kn-IN`), Tamil (`ta-IN`),
Telugu (`te-IN`), Odia (`od-IN`), English (`en-IN`) — for both speech in and out.

---

## 8. Run the app on a device

The backend (from [§2](#2-quick-start)) must be running first. The kiosk is the **Android app**.

**Prerequisites:** Flutter SDK 3.35.x, and an Android device/emulator on the **same Wi-Fi** as the
backend machine.

**1. Point the app at the backend** — edit [`aawaaz-mobile/.env`](aawaaz-mobile/.env):

```
API_SCHEME=http
API_HOST=192.168.1.50   # your computer's LAN IP (hostname -I); use 10.0.2.2 for an emulator
API_PORT=8080
```

`.env` is read at launch, so do a full restart after changing it. (`.env` is git-ignored — it's
your machine's address, not a secret.)

**2. Run it:**

```bash
cd aawaaz-mobile
flutter pub get
flutter run          # add -d <device-id> if several devices are connected
```

Grant **camera + microphone** permissions on first launch. To register the first worker, open the
discreet **manager** entry (top-right) → log in → **Register worker**.

**Tests / analysis:**

```bash
cd aawaaz-mobile && flutter analyze && flutter test   # app
cd aawaaz-backend && ./mvnw test                      # backend
```

---

## 9. API reference

Base URL `http://<host>:8080`, JSON. The Sarvam-backed endpoints return **503** when no key is set
so the app can fall back.

| Method & path | Purpose |
|---|---|
| `POST /api/auth/login` | Manager (or worker) login by username + password. |
| `POST /api/auth/face` | Log in a worker by face photo (1:N match). |
| `POST /api/workers` | Register a worker (phone + face); returns the generated Employee ID. |
| `GET /api/workers` | List active workers (manager worker-management). |
| `PATCH /api/workers/{id}` | Update a worker's details (name, phone, language, username, PIN, face). |
| `DELETE /api/workers/{id}` | Deactivate a worker (soft-delete; history kept). |
| `GET /api/requests?from=YYYY-MM-DD&to=YYYY-MM-DD` | Tickets created in a date range (inclusive, IST). |
| `GET /api/export/requests.xlsx?from=…&to=…` | Download an `.xlsx` (Workers + Tickets sheets). |
| `POST /api/requests` | File a request. |
| `GET /api/requests?date=YYYY-MM-DD` | Dashboard listing for a day (priority-sorted, grouped by local tz). |
| `GET /api/requests?workerId={id}` | A worker's own requests. |
| `GET /api/requests/{id}` | Look up one request by ticket number. |
| `PATCH /api/requests/{id}` | Manager update: status and/or comment. |
| `POST /api/intent` | Classify an utterance → intent + ticket no. + category (rules + Sarvam LLM). |
| `POST /api/disposition` | Parse a manager's spoken reply → `{ comment, status }` (rules + Sarvam LLM). |
| `POST /api/stt` | Batch speech-to-text (Sarvam). |
| `WS /ws/stt?lang=…` | Realtime STT relay → Sarvam streaming (server-side VAD). |
| `POST /api/tts` | Text-to-speech (Sarvam Bulbul) → base64 WAV. |
| `GET /api/categories` · `PUT /api/categories/{key}/priority` | List / re-prioritise categories. |
| `POST /api/debug/event` | Live conversation trace in the backend log (debug aid). |
| `GET /actuator/health` | Service health check. |

---

## 10. Tech stack

- **App:** Flutter (Android + web). `camera` + `google_mlkit_face_detection` (face presence),
  `record` (mic streaming / recording), `web_socket_channel` (streaming STT), `audioplayers`
  (Sarvam TTS playback), `speech_to_text` + `flutter_tts` (device fallbacks), `provider`,
  `http`, `flutter_dotenv`.
- **Backend:** Java 17, Spring Boot 4 (Web MVC + WebSocket, Spring Data JPA), H2 in-memory DB,
  BCrypt. Relays to the **Sarvam** APIs (STT, chat LLM, translate, TTS).
- **Face server:** Python (FastAPI) + **InsightFace / ArcFace (ONNX, CPU)**; the backend does the
  1:N cosine match. Packaged in the **same container** as the backend.

---

## 11. Project docs

- [`DESIGN.md`](DESIGN.md) — the product vision.
- `SPEC_V1.md … SPEC_V8.md` — the spec for each build increment (V1 app → V2 backend →
  V3 integration → V4 translation/voice → V5 face → V6 voice kiosk → V8 Employee ID + dashboard).
- [`FIX_PLAN.md`](FIX_PLAN.md) — the device-testing fine-tuning plan (number parsing, translation,
  latency via Sarvam streaming STT + TTS).
- [`CALL_NOTIFICATION_PLAN.md`](CALL_NOTIFICATION_PLAN.md) — the decision voice-callback design.
- [`WORKER_MANAGEMENT_PLAN.md`](WORKER_MANAGEMENT_PLAN.md) — the worker list / edit / deactivate design.
- [`VOICE_DISPOSITION_PLAN.md`](VOICE_DISPOSITION_PLAN.md) — the manager-replies-by-voice design.
- [`EXPORT_AND_REPORT_API_PLAN.md`](EXPORT_AND_REPORT_API_PLAN.md) — the Excel export + date-range report design.

---

## 12. Notes & limitations

- **In-memory database** — all data (except the seeded manager and categories) resets each time the
  backend restarts. Face embeddings live here too, so they also reset.
- **Timezone** — the dashboard groups tickets by `app.timezone` (default `Asia/Kolkata`); override
  with `APP_TIMEZONE` for another region. Timestamps are stored in UTC.
- **Face login** is Android-only and has **no liveness/anti-spoofing** (hackathon scope). The face
  server stores only the embedding, not the photo.
- **Network** — for local development the app talks to the backend over plain HTTP; cleartext is
  enabled for that. Live Sarvam features need outbound HTTPS/WSS to `api.sarvam.ai`.
- **Web build** — the app can build for the web, but the full voice + face kiosk experience is the
  Android app; the browser serves a limited preview.
