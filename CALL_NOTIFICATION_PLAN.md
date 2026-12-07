# Voice Callback on Manager Decision — Implementation Plan

## 1. Goal

When a manager records a **decision** on a worker's request, the backend places an
automated **voice call** to that worker's phone. The call:

1. Dials the worker (`to`) in their own language (`language`).
2. Plays an intro (`text`) — *"This is a call from Aawaaz. The supervisor has made a
   decision on your request number **N**. Press 1 to hear the decision."*
3. When the worker **presses 1**, plays the decision (`decision_text`) — the manager's
   reply in the worker's language.

This closes the loop we identified: today a worker must physically return to the kiosk to
learn their request was answered. We already collect their phone number (V8) but never use
it — this uses it.

## 2. The external dialer service (already built, outside this repo)

```
POST {CALL_SERVICE_URL}/v1/calls
Content-Type: application/json
{
  "to":            "+917003598989",         // worker phone, E.164
  "language":      "hi-IN",                   // worker's language
  "text":          "…अनुरोध संख्या 7 पर… 1 दबाएँ।",   // intro IVR line (ticket # is dynamic)
  "decision_text": "आपका अनुरोध स्वीकृत हो गया है। धन्यवाद"  // played after the worker presses 1
}
```

- The dialer handles telephony, TTS, and the "press 1" IVR. **We only build the request.**
- **The host (`44.204.105.23`) is secret and MUST come from the environment — never
  committed to git.** It is injected via `CALL_SERVICE_URL`. When that env var is blank,
  the feature is **off** (no dialing) — this keeps local runs and tests from calling real
  phones.

## 3. End-to-end flow

```
Manager opens the dashboard reply sheet → types a decision → Save
        │
        ▼
PATCH /api/requests/{id}  (status + managerComment)         [existing]
        │
RequestService.update():
  • saves the comment                                        [existing]
  • translates it to the worker's language  → manager_comment_translated   [existing]
  • NEW → CallService.notifyDecision(worker, request)  (async, fire-and-forget)
        │
        ▼
CallService:
  • skip if feature off / phone missing
  • to            = worker.phoneCountryCode + worker.phoneNumber
  • language      = worker.languageCode
  • text          = call_templates[language].intro_text  with {ticket} → request.id
  • decision_text = request.managerCommentTranslated (→ managerComment fallback)
  • POST {CALL_SERVICE_URL}/v1/calls   → log outcome, stamp notified_at
```

## 4. What already exists (so scope is clear)

| Needed | Status |
|---|---|
| Worker phone (`phone_country_code`, `phone_number`) | ✅ `users` table (V8) |
| Worker language (`language_code`) | ✅ `users` table |
| Decision in worker's language (`manager_comment_translated`) | ✅ built in `RequestService.update()` |
| The dashboard "reply + status" save path | ✅ `PATCH /api/requests/{id}` |
| `RestClient` + env-config pattern to mirror | ✅ `TtsService`, `ReplyTranslationService` |

**Net new work is small:** one service, one template table, a config block, and a hook.

## 5. Field-by-field payload mapping

| Field | Source | Notes |
|---|---|---|
| `to` | `worker.phoneCountryCode + worker.phoneNumber` | e.g. `+91` + `7003598989` → `+917003598989`. Skip the call if either is missing. |
| `language` | `worker.languageCode` | `hi-IN` / `bn-IN` / `en-IN` |
| `text` | `call_templates[language].intro_text`, `{ticket}` → `request.id` | the only dynamic part is the ticket number |
| `decision_text` | `request.managerCommentTranslated` → `managerComment` (fallback) | already in the worker's language |

## 6. Templates

Stored in a small **DB table** (editable without a redeploy; seeded on startup like
`categories`). Placeholder `{ticket}` is replaced at runtime with the request id.

```sql
-- schema.sql
CREATE TABLE call_templates (
    language_code VARCHAR(8)   PRIMARY KEY,
    intro_text    VARCHAR(1000) NOT NULL   -- contains the {ticket} placeholder
);

-- data.sql (MERGE, idempotent)
MERGE INTO call_templates (language_code, intro_text) KEY (language_code) VALUES
 ('hi-IN', 'यह आवाज़ की ओर से एक कॉल है। आपके द्वारा दर्ज किए गए अनुरोध संख्या {ticket} पर सुपरवाइज़र ने अपना निर्णय ले लिया है। निर्णय सुनने के लिए 1 दबाएँ।'),
 ('bn-IN', 'এটি আওয়াজ-এর পক্ষ থেকে একটি কল। আপনার জমা দেওয়া অনুরোধ নম্বর {ticket}-এর বিষয়ে সুপারভাইজার তাঁর সিদ্ধান্ত নিয়েছেন। সিদ্ধান্ত শুনতে ১ টিপুন।'),
 ('en-IN', 'This is a call from Aawaaz. The supervisor has made a decision on your request number {ticket}. Press 1 to hear the decision.');
```

If a worker's language has no template row → fall back to `en-IN`.

## 7. Backend components to add

1. **`service/CallService.java`** — `RestClient` to `CALL_SERVICE_URL`, mirroring `TtsService`.
   - `isConfigured()` → `CALL_SERVICE_URL` non-blank.
   - `@Async void notifyDecision(User worker, Request req)`:
     guard (configured + phone present) → build body (`LinkedHashMap`, so the JSON key is
     exactly `decision_text`) → POST → log status/body; never throw into the caller.
2. **`domain/CallTemplate.java` + `repository/CallTemplateRepository.java`** — read the
   intro template by language. (Plus the `call_templates` schema/seed above.)
3. **`config/AsyncConfig.java`** — `@EnableAsync` so the call runs off the manager's
   save request (a slow/failed dial never delays or breaks the dashboard save).
4. **Hook in `RequestService.update()`** — after save, when a **non-empty
   `managerComment`** was provided, call `callService.notifyDecision(worker, saved)`.
   (The `worker` is already looked up there for translation — reuse it.)
5. **`application.properties`** — config block (§8).
6. *(Recommended)* **`requests.notified_at TIMESTAMP`** — stamp when a call was placed,
   for audit + an optional "Worker called" indicator on the dashboard card.

No Flutter changes are required for the core feature. The only optional app change is the
"Worker called" indicator on the dashboard card (§11).

## 8. Configuration (host stays in the environment, never in git)

```properties
# Automated voice callback to the worker when a manager records a decision.
# CALL_SERVICE_URL is injected from the environment (secret). Blank → feature OFF.
call.base-url=${CALL_SERVICE_URL:}
call.path=${CALL_SERVICE_PATH:/v1/calls}
call.timeout-seconds=${CALL_TIMEOUT:10}
```

- Set `CALL_SERVICE_URL=http://44.204.105.23` at runtime (docker-compose env / shell / deploy
  secret). It never appears in source or in a committed `.env`.
- Blank by default → unit tests and local dev never place real calls.

## 9. Reliability & safety

- **Async / fire-and-forget:** the dial happens on a separate thread; the dashboard save
  returns immediately and is never failed by a telephony error.
- **Fully gated:** no `CALL_SERVICE_URL` → `CallService` is a no-op (logs "calls disabled").
- **Missing phone:** logged and skipped (older workers may predate the V8 phone field).
- **Timeout:** short read timeout (default 10s) so a hung dialer can't pin a thread long.
- **No PII in error logs** beyond what we already log (ticket id, worker id).

## 10. Dedup

Each time a manager saves a non-empty reply we treat it as a deliberate "notify the worker".
To avoid an accidental double-dial when a sheet is saved twice unchanged, **skip the call if
the decision text is identical to the last one we already called for** (compare against the
previously stored comment). `notified_at` records the last successful dial.

## 11. Manager UX (optional, small)

On the dashboard card, show a subtle **"📞 Worker called"** line when `notified_at` is set,
so the manager knows the worker was already informed. Purely informational.

## 12. Testing

Unit tests (no network — `RestClient` behind a seam / mocked):
- Template substitution replaces `{ticket}` with the request id; unknown language → `en-IN`.
- Request body has the exact keys `to`, `language`, `text`, **`decision_text`**, with the
  right values.
- `to` is `country code + number` concatenated.
- No-op when `CALL_SERVICE_URL` is blank, and when the worker has no phone.
- Duplicate decision text is skipped.

Existing 40 backend tests must stay green (the feature is off in the test profile).

## 13. Implementation order

1. Config block + `CallService` (no-op when unconfigured) + template table/seed + repository.
2. `@EnableAsync` config.
3. Hook into `RequestService.update()`.
4. `notified_at` column + dedup + (optional) dashboard indicator.
5. Tests.

## 14. Out of scope (for now)

- Retrying failed calls / a delivery dashboard.
- Reading the dialer's response schema (unknown) — treated as fire-and-forget; we only log it.
- Structured approve/reject flags — the manager's reply text already carries the decision.

---

## Confirmed decisions

1. **Trigger** — place the call **whenever the manager saves a non-empty reply** (the reply
   *is* the decision; status does not have to be `RESOLVED`).
2. **Control** — **automatic** on save, with **duplicate-skip** (don't re-dial if the
   decision text is unchanged from the last call).
3. **Template storage** — **DB table** `call_templates`, seeded on startup, editable.
4. **Audit + indicator** — **add `requests.notified_at`** and show a **"Worker called"**
   badge on the dashboard card.

### Also confirmed
- `decision_text` = the manager's typed reply **translated to the worker's language**
  (the existing `manager_comment_translated`).
- The only dynamic part of `text` is the **ticket number**; the rest is the fixed
  per-language template.
- The dialer host comes from **`CALL_SERVICE_URL` in the environment, never committed**;
  blank → feature off.
