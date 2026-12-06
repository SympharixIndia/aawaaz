# Aawaaz

**Every worker's voice, on record.**

Aawaaz is a voice-first system that lets factory workers raise everyday requests — leave,
early exit, salary advance, health issues, safety concerns — simply by **speaking in their
own language**, and lets a manager see and act on every request in one prioritized place.
Workers sign in by **face** (with a username + PIN as backup), and requests are **translated**
between the worker's language and the manager's automatically.

---

## 🚀 Run it (one command)

You need **Docker** (with Docker Compose). From the project root:

```bash
docker compose up --build
```

Then open the app in a browser:

**http://localhost:8080**

That's the whole setup — **no `.env` file to edit, no API keys required**. The single
container runs the backend, the face server, and serves the web app together.

- **Manager login:** `admin` / `admin123`
- **Workers:** register (with a face photo), then log in by face or by username + PIN.

> **Optional — live translation.** Without a key the app runs fully; worker/manager text is
> just shown untranslated. To enable Sarvam translation, set a key before starting:
> ```bash
> SARVAM_API_KEY=your_key docker compose up --build
> ```
>
> **Note on the browser camera.** Face login in the browser needs a secure context, so use
> `http://localhost:8080` on the machine running Docker. (The full voice + face experience is
> the Android app; the web UI is the same app served from the backend.)

---

## The problem

In many factories, hundreds of workers depend on a single manager for everything, with no HR
team and no system. Requests get passed by word of mouth, forgotten, or lost in a crowded
shift. Workers who can't read or write forms, or who hesitate to ask, simply go without.

Aawaaz removes the barriers of forms, screens, and language. A worker walks up, is identified,
and says what they need. The app repeats it back to confirm, files it under the right
category, and gives a spoken acknowledgement with a ticket number. The manager opens a
dashboard, sees every request sorted by what matters most (safety and health first), and
replies. The worker can later ask for an update and hear the manager's answer read aloud.

---

## What's in the box

Aawaaz has two parts that work together:

| Part | Path | What it is |
|---|---|---|
| **Mobile app** | [`aawaaz-mobile/`](aawaaz-mobile) | A Flutter (Android + web) app — the on-floor voice interface for workers and the dashboard for managers. |
| **Backend** | [`aawaaz-backend/`](aawaaz-backend) | A Java / Spring Boot service exposing the REST API the app talks to. |
| **Face server** | [`aawaaz-face/`](aawaaz-face) | A small Python (FastAPI) face-embedding service the backend uses for face login. Runs **inside the backend's container**. |

Translation uses the hosted **Sarvam** API. Supporting documents: [`DESIGN.md`](DESIGN.md)
(vision) and the `SPEC_*.md` files (detailed specifications).

---

## Features

**For workers**
- **Register** with a username, name, a numeric PIN, a preferred language (Hindi, Bengali, or
  English), and a **live face photo**.
- **Log in by face** — show your face to the front camera and the backend recognises you.
  Username + PIN works as a backup.
- **File a request by voice** — the app prompts in the worker's language, the worker speaks,
  and the app reads the request back to confirm before filing it. Each request gets a spoken
  **ticket number**. (A "type instead" option is available where speech isn't usable.)
- **Automatic categorization** — requests are sorted into Safety, Health, Early exit, Leave,
  Salary advance, or Other, with an urgency level.
- **Check status** — look up a request by its ticket number **by voice** (say the number) or by
  typing, and hear the current status and the manager's reply read aloud in your own language.

**Automatic translation** — a worker's request is stored in **English** for the manager, and
the manager's reply is translated back into the **worker's language** for playback.

**For managers**
- **One prioritized dashboard** of all requests, grouped by day and sorted by category
  priority (safety and health on top), with an urgency accent for quick scanning.
- **Reply and resolve** — add a comment and move a request through Open → In progress →
  Resolved. The worker can then hear that reply.
- **Tune priorities** — adjust each category's priority; the dashboard re-sorts accordingly.

**Multilingual** — Hindi (`hi-IN`), Bengali (`bn-IN`), and English (`en-IN`), for both speech
input and spoken output.

---

## How it works

The worker kiosk is **voice-only and hands-free** — no buttons. Here is exactly what happens,
step by step, when a worker walks up and says *"I need 2 days of leave."*

```
Face in frame (on-device ML Kit)
   └─▶ POST /api/auth/face ─▶ face server /embed (InsightFace, 1:N) ─▶ worker (name, language)
        └─▶ Greeting (device text-to-speech): "Namaste … how can I help?"
             └─▶ Worker speaks ─▶ record audio ─▶ POST /api/stt ─▶ Sarvam speech-to-text ─▶ text
                  └─▶ POST /api/intent ─▶ Sarvam LLM (or keyword rules)
                       ─▶ { intent: RAISE_REQUEST, category: "leave" }
                       └─▶ Confirm by voice ("You said … correct?") ─▶ yes
                            └─▶ POST /api/requests ─▶ save ticket + Sarvam translate to English
                                 └─▶ Speak the ticket number ─▶ reset for the next person
```

1. **Identify (face).** On-device **ML Kit** detects a face; the app sends one frame to
   `POST /api/auth/face`, which asks the in-container **face server** (`/embed`, InsightFace) for
   the embedding and does a 1:N match → returns the worker with their **preferred language**.
2. **Greet.** The app speaks a greeting in the worker's language using the device's
   **text-to-speech** (on-device, no network).
3. **Speech → text (Sarvam).** The app records the utterance and sends it to `POST /api/stt`; the
   backend forwards it to **Sarvam speech-to-text** and returns the transcript. *(If Sarvam STT is
   unavailable, the app falls back to the device's own speech recogniser.)*
4. **Understand the intent (Sarvam LLM).** The app sends the text to `POST /api/intent`. With a
   Sarvam key, a **Sarvam LLM** classifies it and returns the intent, any ticket number, a cleaned
   problem text, and the **category** (`safety / health / early_exit / leave / advance / other`).
   **Without a key, or on any error, the backend falls back to keyword rules** — so it always
   works. Urgency is derived from the category (safety/health = high, else normal).
5. **Confirm by voice.** The app reads the request back and listens for **yes/no** (hi/bn/en). On
   "no" it re-asks; nothing is filed until the worker confirms.
6. **File the ticket (Sarvam translate).** The app calls `POST /api/requests`; the backend **saves**
   the request (its id is the ticket number) and **translates the text to English** via **Sarvam**
   so the manager reads English. The app then **speaks the ticket number**.
7. **Status checks** work the same way by voice ("what's the status of ticket 2?") → the backend
   returns the status and the manager's reply, **translated back into the worker's language**.

**Who does what**

| Step | Runs on | Sarvam call |
|---|---|---|
| Face presence | Device (ML Kit) | — |
| Face match | Backend → face server (self-hosted InsightFace) | — |
| Speech → text | App → backend → Sarvam | `/speech-to-text` |
| **Intent + category** | App → backend → Sarvam LLM (**or keyword rules**) | `/v1/chat/completions` |
| Yes/No capture | App → backend → Sarvam | `/speech-to-text` |
| Store ticket | Backend → in-memory DB | — |
| Translate (worker↔manager) | Backend → Sarvam | `/translate` |
| All spoken prompts | Device (text-to-speech) | — |

> **Note on the Sarvam key.** It stays **server-side** (never in the app). It is **optional**:
> without it the kiosk still runs — speech-to-text falls back to the device recogniser, intent
> falls back to keyword rules, and text is stored untranslated.

The **manager** side is separate (behind a login): register workers (with a face photo) and the
prioritised dashboard to reply/resolve. Scanning only ever runs on the kiosk home screen.

---

## Getting started

You need two things running: the **backend** (the API) and the **app** (on an emulator or an
Android phone). Start the backend first.

### Prerequisites
- **Java 17+** (for the backend; the Maven wrapper is bundled, so Maven itself isn't needed).
- **Flutter SDK** 3.35.x ([install guide](https://docs.flutter.dev/get-started/install)).
- An **Android device or emulator**. For a physical phone, keep it on the same Wi-Fi as the
  computer running the backend.

### 1. Run the backend

```bash
cd aawaaz-backend
./mvnw spring-boot:run
```

The API starts on **`http://localhost:8080`**. It uses an in-memory database that is created
fresh on each start and seeded with the default manager and the category list. Check it's up:

```bash
curl http://localhost:8080/actuator/health
```

**Translation** (worker speech → English for the manager; manager reply → the worker's
language) uses the [Sarvam](https://sarvam.ai) API. Provide a key via the environment to enable
it; without it, text is stored/shown untranslated:

```bash
SARVAM_API_KEY=your_key_here ./mvnw spring-boot:run
```

> `./mvnw spring-boot:run` starts only the Java backend — fine for the voice + translation
> flows. **Face login also needs the face server running.** The easiest way to get everything
> (backend + face server) is **Docker** — see [Running with Docker](#running-with-docker).

Run the backend tests with:

```bash
cd aawaaz-backend
./mvnw test
```

### 2. Point the app at the backend

The app reads the backend address from [`aawaaz-mobile/.env`](aawaaz-mobile/.env):

```
API_SCHEME=http
API_HOST=10.0.2.2
API_PORT=8080
```

Set `API_HOST` for your target:
- **Android emulator** → `10.0.2.2` (this is the host machine as seen from the emulator).
- **Physical phone (same Wi-Fi)** → your computer's LAN IP, e.g. `192.168.1.50`
  (find it with `hostname -I`).

`.env` is read when the app launches, so after changing it do a full restart of the app.

### 3. Run the app

```bash
cd aawaaz-mobile
flutter pub get
flutter run
```

If more than one device is connected, target one explicitly, e.g.
`flutter run -d <device-id>` (list them with `flutter devices`).

**In a browser (web):** the app also builds for the web.

```bash
cd aawaaz-mobile
flutter run -d chrome          # or: flutter build web  → serve build/web/
```

For the web build set `API_HOST=localhost` (a browser can't use the emulator's `10.0.2.2`). The
backend enables CORS for this. Microphone/speech works on `http://localhost` or HTTPS (Chrome
recommended); the "type instead" options cover anything speech can't.

Analyze and test the app:

```bash
cd aawaaz-mobile
flutter analyze
flutter test
```

### Default manager login
- **Username:** `admin`
- **Password:** `admin123`

---

## Using the app

**As a worker**
1. On the home screen, tap **Register (new worker)**: enter username, name, numeric PIN and
   language, then **Capture face** with the front camera.
2. Tap **Register a request** → **Scan face** (or use username + PIN), then speak your request
   when prompted. Confirm it when the app reads it back — you'll get a ticket number.
3. Tap **Check request status** → log in → **say your ticket number** (or type it) and hear the
   current status and any manager reply, in your own language.

**As a manager**
1. Tap **Manager** and log in with `admin` / `admin123`.
2. Review the day's requests (safety/health first). Tap one to add a comment and set its
   status. Use the date picker to view other days and pull down to refresh.
3. Use the priorities screen to adjust how categories are ranked.

---

## API reference

Base URL: `http://<host>:8080`. All JSON.

| Method & path | Purpose |
|---|---|
| `POST /api/auth/login` | Log in (manager or worker) by username + password. |
| `POST /api/auth/face` | Log in a worker by face photo (1:N match). |
| `POST /api/stt` | Speech-to-text (Sarvam). 503 if no key → app uses device STT. |
| `POST /api/intent` | Classify an utterance → intent + ticket no. + category (Sarvam LLM, or keyword rules). |
| `POST /api/workers` | Register a worker (optionally enrolling a face). |
| `POST /api/requests` | File a request. |
| `GET /api/requests?date=YYYY-MM-DD` | Manager listing for a day (priority-sorted). |
| `GET /api/requests?workerId={id}` | A worker's own requests. |
| `GET /api/requests/{id}` | Look up a single request by ticket number. |
| `PATCH /api/requests/{id}` | Manager update: status and/or comment. |
| `GET /api/categories` | List categories with priorities. |
| `PUT /api/categories/{key}/priority` | Set a category's priority. |
| `GET /actuator/health` | Service health check. |

---

## Running with Docker

From the repository root, one command builds and starts everything (the Java backend **and**
the self-hosted face server, in a single container):

```bash
docker compose up --build
```

The API comes up on **`http://localhost:8080`** (in-memory DB, seeded with `admin`/`admin123`
and the categories); the face server runs inside the same container. The mobile/web app then
points its `API_HOST` at this host. The first build is slow — it bakes in the face model.

**Translation** is optional: provide a Sarvam key and `docker compose` picks it up automatically
— either export it, or copy `.env.example` to `.env` and fill it in:

```bash
export SARVAM_API_KEY=your_key_here    # (or: cp .env.example .env && edit)
docker compose up --build
```

Without a key the app still runs; text is just stored/shown untranslated. The backend needs
outbound HTTPS to `api.sarvam.ai` for live translation.

---

## Tech stack

- **App:** Flutter (Android + web), `provider` for state, `speech_to_text` + `flutter_tts` for
  voice, `camera` for face capture, `http` + `flutter_dotenv` for backend calls.
- **Backend:** Java 17, Spring Boot 4 (Spring Web MVC, Spring Data JPA), H2 in-memory
  database, BCrypt password hashing. Translation via the **Sarvam** API.
- **Face server:** Python (FastAPI) + **InsightFace / ArcFace (ONNX, CPU)** for embeddings;
  the backend does the 1:N cosine match. Packaged in the same container as the backend.

---

## Notes

- The backend database is **in-memory**: all data (except the seeded manager and categories)
  resets each time the backend restarts.
- Speech uses the Android on-device engines, so the `hi-IN` / `bn-IN` / `en-IN` voices should
  be installed on the device (Settings → Languages & input → voice). Where a voice isn't
  available, use the app's "type instead" option.
- For local development the app talks to the backend over plain HTTP; cleartext traffic is
  enabled for that purpose.
- **Face login** is Android-only and has no liveness/anti-spoofing check (hackathon scope); face
  embeddings live in the in-memory DB, so they also reset on restart. Username + PIN is the backup.
