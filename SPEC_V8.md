# Aawaaz — V8 Spec (worker identity + manager dashboard)

*Every worker's voice, on record.*

V8 strengthens **worker identity** and makes the **manager dashboard** genuinely usable:

1. Every worker gets an **auto-generated Employee ID** and a **phone number** (captured at
   registration).
2. The manager dashboard shows the **Employee ID** on every request card, adds **status filters**
   (Pending / Resolved), and gets a cleaner, more interactive layout.

Builds on V2–V6. (V7 was the branding pass — logo, app icon, brand palette — which shipped
without a separate spec.)

> **Status:** drafting, spec-first. **No code yet.** Decisions below are proposed; the few open
> questions are listed in §8 for confirmation before build.

---

## 1. The idea

- **Employee ID (auto-generated).** When the manager registers a worker, the backend assigns a
  short, human-readable **Employee ID** (e.g. `EMP0007`). It's stored on the worker, shown back
  to the manager on successful registration, and printed on every request card in the dashboard
  so the manager always knows *who* raised a request.
- **Phone number (captured at registration).** The registration form takes a **country code**
  (default `+91`) and the worker's phone number. It's stored on the worker and shown on the
  dashboard card (so a manager can reach the worker).
- **Dashboard filters + polish.** The manager can one-tap filter the day's requests by
  **All / Pending / Resolved**, see **counts** per bucket, and read cleaner cards (worker name +
  Employee ID + phone, category, urgency, status, time, request text, and any reply).

---

## 2. Decisions (confirmed)

- **Employee ID format:** `EMP` + a 4-digit zero-padded number derived from the worker's database
  id — e.g. id `7` → `EMP0007`. Unique, stable, human-readable. Generated **server-side** at
  registration (workers only; managers have none).
- **Phone:** stored as two parts — **country code** (`phone_country_code`, default `+91`) and the
  **national number** (`phone_number`, digits only). **Required** for workers. Light validation:
  country code `+` and 1–3 digits; national number 6–15 digits (10 for `+91`).
- **Dashboard filters:** `All / Pending / Resolved`, where **Pending = open + in-progress**.
  Filtering is **client-side** on the already-loaded day's list (instant, no extra calls), with a
  live **count** on each chip.
- **Card shows:** `#ticket`, worker **name**, **Employee ID**, **phone**, category, urgency,
  status, created time, the request (English for the manager + original), and the manager's reply
  if present. Per-card **status + comment editing** stays as it is today.
- **No breaking changes** to the worker kiosk flow or existing APIs' behaviour; only additive
  fields.

---

## 3. Data model changes

`users` gains three nullable columns (null for managers / pre-existing rows):

| Column | Type | Notes |
|---|---|---|
| `employee_id` | `VARCHAR(16)` UNIQUE | e.g. `EMP0007`; set at worker registration |
| `phone_country_code` | `VARCHAR(5)` | e.g. `+91` |
| `phone_number` | `VARCHAR(20)` | national number, digits only |

`User.java` gains the matching fields. The seeded manager row has none.

---

## 4. API changes

**Registration — `POST /api/workers`** (additive request fields):
```jsonc
{
  "username": "...", "name": "...", "password": "...",
  "languageCode": "hi-IN", "profession": "operator",
  "phoneCountryCode": "+91", "phoneNumber": "9876543210",   // NEW (required for workers)
  "photoBase64": "..."                                       // optional (face)
}
```
Response (`UserResponse`) gains `employeeId`, `phoneCountryCode`, `phoneNumber` so the app can show
the generated ID after registration.

**Request listing — `GET /api/requests`** (additive response fields): each `RequestResponse` gains
- `workerEmployeeId` (e.g. `EMP0007`)
- `workerPhoneCountryCode`, `workerPhoneNumber`

so the dashboard card can show who raised it and how to reach them. The existing optional
`status` / `date` / `categoryKey` query filters are unchanged (the dashboard filters client-side).

No new endpoints.

---

## 5. App changes

**Registration screen (manager)**
- Add a **phone** input: a small country-code field (default `+91`) + the number (numeric
  keyboard, digits only). Required.
- On success, show the **generated Employee ID** in the confirmation (e.g.
  *"Worker Ramesh registered — EMP0007"*).

**Manager dashboard**
- **Filter chips** at the top: `All (n) · Pending (n) · Resolved (n)` — tap to filter the day's
  list; counts update with the data. Pending = open + in-progress.
- **Summary** of the selected day (e.g. a header line with the counts).
- **Request card redesign:** clearer hierarchy — ticket + status at top; **worker name +
  Employee ID + phone**; category & urgency chips (urgency colour-coded); the request text
  (English prominent, original secondary); created time; the manager's reply if any; and the
  existing **edit (status + comment)** action.
- Empty-state per filter ("No pending requests for this day").
- Keep: day picker, pull-to-refresh, backend priority ordering, reload after an edit.

*(Nice-to-have, optional: tap the phone to call via `url_launcher` — flagged, not required.)*

---

## 6. Out of scope for V8

- Editing Employee ID / phone after registration.
- Worker-facing display of the Employee ID (it's spoken flow; the ID is for the manager).
- Search, pagination, CSV export, analytics.
- Any change to the voice kiosk flow.

---

## 7. Implementation tracker

Each step is its own commit on this branch (spec-first; build after sign-off).

### Step V8-1 — Data model
Add `employee_id`, `phone_country_code`, `phone_number` to `schema.sql` + `User.java`.

### Step V8-2 — Registration (backend)
`WorkerRegistrationRequest` + `UserService.registerWorker`: store phone, generate `EMP####` after
the id is assigned; `UserResponse` returns the new fields.

### Step V8-3 — Request listing (backend)
`RequestResponse` + the listing query/mapping include the worker's Employee ID and phone.

### Step V8-4 — Registration form (app)
Phone field (country code + number) with validation; show the generated Employee ID on success.

### Step V8-5 — Dashboard filters + Employee ID on cards (app)
Filter chips (All/Pending/Resolved) with counts; show Employee ID + phone on each card.

### Step V8-6 — Dashboard UI polish (app)
Card redesign, summary header, empty states, colour-coded urgency.

### Step V8-7 — Verify
Register a worker (phone + generated ID), raise a request, confirm the card shows the Employee ID
and the filters work.

---

## 8. Open questions — all confirmed ✅

1. **Employee ID format** — `EMP0007` (EMP + 4-digit id). ✅
2. **Phone** — country code + national number stored separately, **required**, default `+91`,
   10-digit India validation. ✅
3. **Filter buckets** — `All / Pending / Resolved`, Pending = open + in-progress. ✅
4. **Phone on the card** — show **Employee ID + phone**. ✅

Ready to build.
