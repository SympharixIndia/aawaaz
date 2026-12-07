# Voice Disposition (manager replies by voice) — Implementation Plan

## 1. Goal

Let the manager record a disposition **by voice** in the dashboard reply sheet, instead of only
typing. The manager speaks one English utterance (e.g. *"Approve the leave, come back Monday, mark
it resolved"*); Aawaaz transcribes it, **extracts the reply text + the status**, pre-fills the
sheet, and the manager **reviews and taps Save** — never auto-committed.

## 2. Confirmed decisions

- **Scope:** voice **+ status parsing** — one utterance → `{comment, status}`, shown for
  confirmation. Voice never saves on its own.
- **Language:** **English only** (`en-IN`), fixed. No picker, no dependency on the manager's
  profile language.
- **Status not spoken** → keep the ticket's current status (don't guess).
- **Empty message** (they only set a status) → allowed; Save works, but no voice callback fires
  (there's nothing to read back).
- **Parser:** a dedicated `POST /api/disposition` endpoint.

## 3. What this reuses (so it's mostly UI)

- **STT** is already built — streaming (`/ws/stt`), batch (`/api/stt`), device fallback, all in
  `VoiceService`. The sheet reuses it; no new STT work.
- **Downstream is unchanged:** the reply still goes through the existing `PATCH /api/requests/{id}`
  → translate to the worker's language → read back on status check → **voice callback**. Voice only
  changes *how the text + status get into the sheet*.
- The parser mirrors the kiosk's proven **rule-first + Sarvam LLM + graceful fallback** pattern
  (`IntentService`).

## 4. Flow (reply sheet)

```
Open a card ─▶ reply sheet
  • Tap the mic ─▶ "Listening…" (waveform) ─▶ speak the decision in English
  • STT (stream → batch → device) ─▶ transcript
  • POST /api/disposition {text, language:"en-IN"} ─▶ { status, comment }
  • Pre-fill: comment field = comment; status control = status (if one was detected)
    └─ a subtle "from your voice" note; manager edits anything
  • Save ─▶ PATCH /api/requests/{id}  (unchanged downstream)
```

## 5. Backend

### `POST /api/disposition`
- **Request:** `{ "text": string, "language": "en-IN" }`
- **Response:** `{ "status": "OPEN"|"IN_PROGRESS"|"RESOLVED"|null, "comment": string }`
  (`status: null` = the manager didn't indicate one → keep current.)

### `DispositionService.parse(text, language)`
- **LLM path (primary, when a Sarvam key is set):** the `sarvam-105b` chat model returns
  `{status, comment}` — it separates the *message to the worker* from the *status command*
  ("mark it resolved" is dropped from the comment). Reuses the existing chat config
  (`sarvam.*`, `intent.chat-*`), ObjectMapper JSON parsing, and fence/prose tolerance.
- **Fallback (no key / error / unparseable):** English keyword rules for the status
  (approve/reject/done → RESOLVED, working/looking into → IN_PROGRESS, open/pending → OPEN,
  else null) + the **full transcript as the comment**. The manager edits before saving, so a
  rough parse is harmless.

No change to `PATCH /api/requests`, translation, or the callback.

## 6. App

- **`BackendService.parseDisposition(text)`** → `({QueryStatus? status, String comment})`
  (POST `/api/disposition`, language fixed `en-IN`).
- **`SpeechInput` helper** (`lib/services/speech_input.dart`) — one `listen()` that runs the
  streaming → batch → device fallback (factored so the kiosk stays untouched; it can adopt it
  later). Longer windows suit desk dictation (≈20 s cap, 1.5 s trailing pause).
- **`_CommentSheet`** (dashboard reply sheet) — a **"Speak reply"** mic button; a listening state
  with the `VoiceWave`; on result it fills the comment field and sets the status control, with a
  "from your voice" note. Everything stays editable; **Save is unchanged**.

## 7. Edge cases & safety

- **Human-in-the-loop:** the parsed status + comment are always shown for review; voice never
  saves or closes a ticket by itself.
- **Status not detected** → the status control is left as-is.
- **Empty comment** → allowed (status-only update); the callback simply doesn't fire.
- **STT/LLM unavailable** → device STT + the keyword fallback keep it working; worst case the
  manager just types (unchanged).
- **Web** — browser STT is limited (same as the kiosk); the mic button is Android-only, typing
  works everywhere.

## 8. Testing

- **Backend:** `DispositionServiceTest` (no network) — keyword status rules (approve→RESOLVED,
  working→IN_PROGRESS, pending→OPEN, none→null); LLM JSON parsing incl. fences and a NONE status;
  fallback puts the full text in the comment when there's no key.
- **App:** `flutter analyze` clean; existing tests stay green.

## 9. Implementation order

1. Backend: DTOs → `DispositionService` → `DispositionController` → tests.
2. App: `BackendService.parseDisposition` → `SpeechInput` helper → reply-sheet voice UI.

## 10. Out of scope

- Non-English manager dictation (fixed English for now).
- Fully hands-free save (voice always goes through the review + Save step).
- Setting status/replies across multiple tickets in one utterance.
