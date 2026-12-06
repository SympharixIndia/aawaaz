# Aawaaz — V6 Spec (voice-only kiosk + intent routing)

*Every worker's voice, on record.*

V6 turns Aawaaz into a **hands-free, button-free kiosk** for workers who cannot read or write.
The worker never taps anything: they simply stand in front of the device, are **recognised by
face automatically**, and are **asked in their own language how they can help** — then they
**just speak**. The system figures out from their speech **what they want** (raise a request or
check a status) and does it, confirming by voice. Builds on V2–V5 (backend, translation, face
recognition).

> **Status:** drafting, spec-first. **No code yet.** Decisions below are confirmed; open risks
> are called out in §10.

---

## 1. The idea

Aawaaz V6 has **two entry points**, for two very different users:

- **Worker kiosk (always-on, no buttons).** The front camera is always scanning. When a
  registered worker steps in front, they are **logged in automatically by face** (1:N). The
  kiosk greets them by name **in their language** — *"Namaste Ramesh, how can I help you?"* —
  and starts listening. The worker speaks naturally:
  - *"I need leave tomorrow"* → the kiosk **raises a request** (categorises, translates, files it)
    and **speaks back a ticket number**.
  - *"What happened to my ticket forty-two?"* → the kiosk **reads back the status** and the
    manager's reply, **in the worker's language**.
  There are **no buttons and no text to read** anywhere in this flow. What the worker wants is
  inferred from their **voice alone** (intent detection).

- **Manager access (separate link, behind login).** The manager signs in (`admin`/`admin123`)
  and can do exactly two things: **register a worker** on the worker's behalf (including the
  live face capture), and **open the manager dashboard**. Workers can no longer register
  themselves — the manager always does it.

This removes the last barrier in V1–V5: the worker previously had to **read four buttons** and
pick one. In V6 the worker reads nothing and taps nothing.

---

## 2. Decisions (confirmed)

- **No buttons / no reading for workers.** The entire worker experience is voice + face.
- **Always-on face login loop.** The camera continuously looks for a face; on a match the
  worker is logged in automatically (reuses the V5 1:N backend, `POST /api/auth/face`).
- **Intent detection is hybrid, and runs on the backend** (new `POST /api/intent`):
  - **LLM path** — when `SARVAM_API_KEY` is set, a Sarvam LLM classifies the intent and
    extracts the ticket number / problem text from free natural speech.
  - **Rule fallback** — when no key is set (or the LLM is unreachable/times out), a
    keyword + spoken-number rule classifier runs. **The kiosk therefore always works, with no
    key required**, and gets smarter when a key is present.
  - Keeping it on the backend keeps the API key **server-side** (never shipped in the APK) and
    gives **one** implementation for both the app and any future web kiosk.
- **Two intents only:** `RAISE_REQUEST` (this also covers a worker who just states their problem
  directly) and `CHECK_STATUS`. Anything not clearly a status check is treated as a request.
- **Primary target: an Android tablet in kiosk mode** — smoothest voice (native TTS, no browser
  choppiness) and face login is already proven on Android (V5). Web kiosk is a later option (§9).
- **Unknown face → speak a prompt, keep scanning.** An unrecognised person hears (in a default
  language) *"Please ask your manager to register you,"* and the kiosk keeps scanning.
- **Confirm-back before filing.** The kiosk repeats the understood request and waits for a spoken
  yes/no before storing it (guards against speech-to-text mistakes).
- **Session auto-reset.** After a request/status is done — or after a short silence — the kiosk
  speaks a closing line and returns to scanning for the next person.
- **Manager still logs in** (`admin`/`admin123`). Worker self-registration is **removed**.
- **No liveness / anti-spoofing, no consent/retention** — out of scope (hackathon), as in V5.

---

## 3. Architecture — the kiosk state machine

```
          ┌─────────────────────────────── WORKER KIOSK (Android) ───────────────────────────────┐
          │                                                                                        │
  SCANNING ──face present (on-device)──▶ IDENTIFYING ──(POST /api/auth/face)─┐                     │
     ▲  ▲                                                                     │                     │
     │  │                                             ┌── 200 (matched) ──────┤                     │
     │  │                                             │                       ▼                     │
     │  │                                             │                   GREETING  (TTS, worker's  │
     │  │                                             │                       │       language)      │
     │  │                                             │                       ▼                     │
     │  │                                             │                   LISTENING (STT)           │
     │  │                                             │                       │                     │
     │  │                                             │                       ▼                     │
     │  │                                             │         (POST /api/intent {text, lang})     │
     │  │                                             │                       │                     │
     │  │                           speak "see your   │          ┌── RAISE_REQUEST ──▶ CONFIRM ──▶ FILE ──▶ speak ticket #
     │  └── 401 (no match) ─────────┤ manager"        │          │
     │                              ▼                 │          └── CHECK_STATUS ──▶ (ask ticket # if needed) ──▶ FETCH ──▶ speak status + reply
     └────────── closing line / silence timeout ◀─────┴──────────────────────────────────────────────┘

          ┌─────────────────────────────── MANAGER (separate link) ──────────────────────────────┐
          │  /manager ──▶ login (admin/admin123) ──▶  [ Register worker (+face) ]  [ Dashboard ]   │
          └────────────────────────────────────────────────────────────────────────────────────────┘
```

**Face presence trigger.** To avoid hammering the backend every frame, the kiosk detects that a
face is *present* **on-device** (lightweight) and only then captures **one** frame and calls
`POST /api/auth/face` for the 1:N match. A short **cooldown** after each attempt prevents
re-triggering on the same person. (On-device presence detection via `google_mlkit_face_detection`;
see §7. A timed-capture fallback is acceptable if ML Kit is not wired up.)

**Intent routing** (after the worker speaks):
1. STT produces text in the worker's language.
2. `POST /api/intent { text, languageCode }` → `{ intent, ticketNumber?, requestText? }`.
3. `RAISE_REQUEST` → reuse the V4 create flow (categorise → translate to English → store) →
   speak the ticket number.
4. `CHECK_STATUS` → if no ticket number was extracted, ask for it by voice and parse the spoken
   digits (reuse `parseSpokenTicket`) → fetch → speak status + the manager's reply translated
   into the worker's language.
5. If intent is `UNKNOWN`/low-confidence, re-prompt **once**: *"Do you want to raise a new
   request, or check an existing one?"*

---

## 4. Intent detection (the new engine)

`POST /api/intent`
- **Request:** `{ "text": "<recognised speech>", "languageCode": "hi-IN|bn-IN|en-IN" }`
- **Response:** `{ "intent": "RAISE_REQUEST|CHECK_STATUS|UNKNOWN", "ticketNumber": <int|null>, "requestText": "<string|null>" }`

**LLM path (when `SARVAM_API_KEY` is set).** A single chat call with a strict-JSON instruction:
classify into `RAISE_REQUEST` or `CHECK_STATUS`; for a status query extract the **ticket number**
(digits) if present; for a request return the **cleaned problem text**. Short prompt, low latency,
and a **timeout** → on any error/timeout fall straight through to the rule path.

**Rule fallback (always available, no key).**
- Normalise digits across ASCII / Devanagari / Bengali numerals (shared with `parseSpokenTicket`).
- `CHECK_STATUS` if the text contains status keywords **or** is essentially just a number, e.g.
  `status, check, ticket, स्थिति, टिकट, जाँच, स्टेटस, কি অবস্থা, স্ট্যাটাস, টিকিট` → extract the
  number if present.
- Otherwise `RAISE_REQUEST` with `requestText` = the original utterance (the "just state the
  problem" case).

**Yes/No for confirm-back** is a tiny built-in matcher (`haan/हाँ/yes`, `nahi/नहीं/না/no`), handled
in the app — no round-trip needed.

---

## 5. Data model

**No schema change.** V6 reuses:
- `users.face_embedding` (V5) for 1:N auto-login and the worker's `language_code` for greeting/STT.
- `requests` (+ translation columns from V4) for raising and reading back requests.

Intent is **transient** — classified per utterance, never stored.

---

## 6. API changes

| Endpoint | Status | Purpose |
|---|---|---|
| `POST /api/auth/face` | **reused** (V5) | 1:N face identification → the logged-in worker (+ `languageCode`). |
| `POST /api/intent` | **new** | Classify an utterance → `{intent, ticketNumber?, requestText?}` (hybrid: Sarvam LLM or rules). |
| `POST /api/requests` | reused (V4) | File a request (categorise + translate to English). |
| `GET /api/requests/{ticket}` | reused | Read a request's status + manager reply for read-back. |
| `POST /api/workers` | reused (V5) | Manager registers a worker (+ face embedding). |
| `GET /api/requests`, dashboard, categories | reused | Manager dashboard. |

No breaking changes to existing endpoints.

---

## 7. App changes (Android)

**New / changed screens**
- **`KioskScreen`** (the new default/home). Owns the state machine in §3: a subtle live camera
  preview, on-device face-presence detection, auto 1:N login, TTS greeting, STT capture, intent
  routing, confirm-back, spoken ticket/status, and auto-reset. Drives the existing request and
  status logic **without any login screen** (the worker is already identified by face).
- **Manager entry.** Reached by a **discreet** affordance only (e.g. a small corner icon or a
  long-press) so workers don't wander into it — never a worker-facing button. Leads to
  `ManagerLoginScreen` → a manager home with **Register worker** and **Dashboard**.
- **`RegistrationScreen`** moves **under the manager** (manager registers on the worker's behalf,
  with the V5 face capture). Removed from the worker flow.
- **`HomeScreen`** (the old 4-button screen) is **retired**.

**New services**
- `IntentService` (app) → calls `POST /api/intent`.
- Reuse `VoiceService` (STT/TTS), `FaceCaptureScreen`/camera, `parseSpokenTicket`, `BackendService`.

**New dependency (proposed):** `google_mlkit_face_detection` for fast on-device face-presence
detection to trigger capture. (Fallback: timed capture every ~2s with a cooldown.)

**Routing / "two hyperlinks".** On Android the two entry points are the **kiosk (home)** and the
**manager** (discreet affordance). If/when a **web kiosk** is added (§9), these become two real
URLs: `/` (kiosk) and `/manager`.

---

## 8. Deployment

- **Same single container** as V5 (Java backend + Python face server). V6 only **adds
  `/api/intent`** to the backend — no new service, no new container.
- **`SARVAM_API_KEY` stays optional.** Without it: translation and intent both fall back
  gracefully (raw text stored; rule-based intent). With it: live translation + LLM intent.
- The Android kiosk points at the backend (local `docker compose` or the hosted deployment).

---

## 9. Out of scope for V6 (noted, not built now)

- **Web kiosk** (always-on face login + voice on web). Natural next step given the live
  deployment, but web needs face login added and has choppier TTS on some OSes — deferred.
- Liveness / anti-spoofing, consent & retention, multi-face crowd handling beyond "one face at a
  time", wake-word, and barge-in (interrupting the TTS by speaking).

---

## 10. Open risks

- **Always-on camera** on a tablet → battery/heat over long periods; fine for a demo, flagged for
  real deployment.
- **LLM latency** could slow the flow → mitigated by a short prompt + timeout + rule fallback.
- **STT accuracy** in noisy factory audio → mitigated by confirm-back before filing.
- **Unregistered worker** can't self-serve by design → mitigated by the spoken "see your manager"
  prompt; manager registration must be quick.

---

## 11. Implementation tracker

Each step is its own **branch → PR** (main is protected). Spec-first; build after sign-off.

### Step V6-0 — Navigation split (scaffold)
Kiosk becomes home; retire the 4-button home; move registration under a manager home reached by a
discreet affordance. No voice logic yet — just the new shell + manager login/dashboard intact.

### Step V6-1 — Backend `/api/intent` (rule-based)
Add the endpoint with the **rule fallback only** first (keywords + spoken numbers). Always works,
no key. Unit-tested across hi/bn/en.

### Step V6-2 — Hybrid LLM intent
Add the Sarvam LLM path with strict-JSON parsing, timeout, and fall-through to V6-1 rules.

### Step V6-3 — Always-on face loop
`KioskScreen`: on-device presence detect → capture → `POST /api/auth/face` → auto-login + TTS
greeting in the worker's language, with cooldown + unknown-face prompt.

### Step V6-4 — Voice intent flow
Listen → `/api/intent` → route to raise/status → confirm-back → file/fetch → speak ticket/status.

### Step V6-5 — Session polish
Closing line, silence timeout, re-prompt on UNKNOWN, graceful reset to SCANNING.

### Step V6-6 — Manager side
Manager home: register worker (+face) and dashboard, both behind `admin`/`admin123`.

### Step V6-7 — Verify on an Android tablet
End-to-end on-device: stand in front → auto-login → speak → request filed / status read back →
reset; unknown face prompt; manager register + dashboard.
