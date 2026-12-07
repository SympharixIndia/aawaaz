# Worker Management (edit & delete) — Implementation Plan

## 1. Goal

Let a manager/supervisor **view the registered workers** and **edit a worker's details** or
**delete** a worker, from the manager area. Registration already exists; this adds the rest of
the lifecycle (read / update / delete).

## 2. Current state

- Workers are only ever **created** — `POST /api/workers`. There is no list, update, or delete
  endpoint, and no worker-list screen in the app.
- `User` fields: `username`, `name`, PIN (`password_hash`), `profession`, `language_code`,
  `employee_id` (auto `EMP####`, derived from the id), `phone_country_code`, `phone_number`,
  `face_embedding`, `created_at`.
- `UserResponse` exposes: `id, username, name, userType, profession, languageCode, employeeId,
  phoneCountryCode, phoneNumber` (no PIN, no face data).
- `requests.worker_id` → **foreign key** to `users.id`. Deleting a worker who has requests must
  be handled (see §4, delete behavior).
- Endpoints are currently **open** (manager auth is enforced only in the app). New endpoints
  follow the same pattern — noted as a limitation in §7.

## 3. Scope

- **Backend:** list workers, update a worker, delete a worker.
- **App:** a "Workers" area in the manager hub → searchable list → edit form / delete.
- **No kiosk changes.**

## 4. Backend

### Endpoints (under `/api/workers`)

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/workers` | List workers (workers only), sorted by name |
| `PATCH` | `/api/workers/{id}` | Update the provided fields (partial update) |
| `DELETE` | `/api/workers/{id}` | Delete the worker (see delete behavior) |

### `WorkerUpdateRequest` (all fields optional — only non-null ones change)

`name`, `profession`, `languageCode`, `phoneCountryCode`, `phoneNumber`, `username`,
`password` (reset the PIN), `photoBase64` (re-enrol the face). Validation runs only when a
field is present (phone regex, PIN length ≥ 4, name/username not blank).

### `UserService`

- `listWorkers()` → `users.findByUserTypeOrderByNameAsc(WORKER)`.
- `updateWorker(id, req)`:
  - load worker → **404** if absent; **400** if the id is a MANAGER (this path edits workers only).
  - if `username` changes → uniqueness check excluding self → **409** on clash.
  - apply provided fields; `password` present → re-hash; `photoBase64` present → re-enrol face
    (a bad photo surfaces **400**, same as registration).
  - `id`, `employeeId`, `createdAt`, `userType` are immutable.
- `deleteWorker(id)`:
  - load → **404**; **400** if the id is a MANAGER (never delete the admin via this path).
  - then apply the chosen **delete behavior** (see Open decisions).

### Repositories

- `UserRepository`: `List<User> findByUserTypeOrderByNameAsc(UserType type)`.
- `RequestRepository`: `long countByWorkerId(Long workerId)` and/or
  `void deleteByWorkerId(Long workerId)` — depending on the delete behavior chosen.

## 5. App

### `BackendService`

- `listWorkers() → List<UserDto>`  (GET `/api/workers`)
- `updateWorker(id, {name, profession, languageCode, phoneCountryCode, phoneNumber, username, password?, photoBase64?}) → UserDto`  (PATCH)
- `deleteWorker(id) → void`  (DELETE)

### Screens

- **Manager home** — add a third hero card **"Workers"** → `WorkerListScreen`.
- **`WorkerListScreen`** — searchable list (by name / employee id). Each row shows name,
  `EMP####`, phone, profession, language, and a subtle "face enrolled" hint. Tap → edit.
  Pull-to-refresh. Styled with the Sunset palette like the dashboard.
- **`WorkerEditScreen`** — the registration form fields, **pre-filled**; a **Save** (PATCH) and
  a **Delete** button behind a confirmation dialog. The PIN field left blank = unchanged; face
  re-capture is optional (blank = keep the existing face).

### Reuse

- Field widgets + validators from `RegistrationScreen`; `FaceCaptureScreen` for re-capture;
  `GradientButton` / `Card` / palette from the recent UI work.

## 6. Edge cases

- Deleting the manager → blocked (400).
- Username uniqueness on edit (excluding the worker themselves).
- Deleting a face-enrolled worker → their face login stops immediately (embedding is gone).
- Worker with existing requests → handled per the delete-behavior decision.
- Blank PIN on edit keeps the old PIN; skipping re-capture keeps the old face.

## 7. Security note

`/api/workers` is **open** today (manager auth is app-side only), and these new endpoints match
that. A real deployment should gate worker admin behind manager authentication — out of scope
for this change, flagged as a known limitation.

## 8. Testing

- **Backend:** list returns workers only; update changes fields, re-hashes a new PIN, enforces
  username uniqueness (409) and rejects editing a manager (400); delete removes the worker
  (and cascades/blocks per the decision), is manager-protected (400), and 404s on a missing id.
- **App:** `flutter analyze` clean; existing tests stay green (widget tests optional).

## 9. Implementation order

1. Backend: repo methods → `WorkerUpdateRequest` → `UserService` list/update/delete →
   controller endpoints → tests.
2. App: `BackendService` methods → `WorkerListScreen` → `WorkerEditScreen` → manager-home card.
3. Polish: search, confirmation dialog, empty/error states.

---

## Open decisions (recommended defaults in **bold**)

1. **Delete behavior** — **cascade: remove the worker *and* their requests, behind a
   confirmation dialog** (matches "delete the entry"). *Alternatives:* block the delete if the
   worker has requests (409 with a count); or soft-delete (mark inactive — face login stops but
   history is kept; needs an `active` flag + filtering).
2. **Editable fields** — always name / profession / language / phone; **also allow editing the
   username, resetting the PIN, and re-capturing the face.** *Alt:* core fields only.
3. **Entry point** — **a "Workers" card on the manager home.** *Alt:* an app-bar action inside
   the dashboard.
