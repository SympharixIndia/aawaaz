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

Delete is a **soft-delete**: deleting a worker sets them **inactive** rather than removing the
row. Their request history is preserved (the dashboard still resolves the worker's name), and
their **face login stops immediately** because face/username auth skip inactive users.

### Schema change

Add an `active` flag to `users` (schema.sql + `User` entity):

```sql
active BOOLEAN NOT NULL DEFAULT TRUE
```

### Endpoints (under `/api/workers`)

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/api/workers` | List **active** workers, sorted by name |
| `PATCH` | `/api/workers/{id}` | Update the provided fields (partial update) |
| `DELETE` | `/api/workers/{id}` | **Deactivate** the worker (soft-delete) |

### `WorkerUpdateRequest` (all fields optional — only non-null ones change)

`name`, `profession`, `languageCode`, `phoneCountryCode`, `phoneNumber`, `username`,
`password` (reset the PIN), `photoBase64` (re-enrol the face). Validation runs only when a
field is present (phone regex, PIN length ≥ 4, name/username not blank).

### `UserService`

- `listWorkers()` → `users.findByUserTypeAndActiveTrueOrderByNameAsc(WORKER)`.
- `updateWorker(id, req)`:
  - load worker → **404** if absent; **400** if the id is a MANAGER (this path edits workers only).
  - if `username` changes → uniqueness check excluding self → **409** on clash.
  - apply provided fields; `password` present → re-hash; `photoBase64` present → re-enrol face
    (a bad photo surfaces **400**, same as registration).
  - `id`, `employeeId`, `createdAt`, `userType`, `active` are immutable via this path.
- `deactivateWorker(id)` (the `DELETE` handler):
  - load → **404**; **400** if the id is a MANAGER (never deactivate the admin).
  - set `active = false`, save. (Requests are untouched — history stays.)
- **Auth filters:** `authenticateByFace` and `authenticate` must skip users where `active` is
  false, so a deactivated worker can no longer log in by face or PIN.

### Repositories

- `UserRepository`: `List<User> findByUserTypeAndActiveTrueOrderByNameAsc(UserType type)`.
- No `requests` changes — soft-delete leaves request rows intact.

## 5. App

### `BackendService`

- `listWorkers() → List<UserDto>`  (GET `/api/workers`)
- `updateWorker(id, {name, profession, languageCode, phoneCountryCode, phoneNumber, username, password?, photoBase64?}) → UserDto`  (PATCH)
- `deleteWorker(id) → void`  (DELETE — soft-delete / deactivate on the server)

### Screens

- **Manager dashboard** — add a **"Manage workers"** app-bar action (a people icon, next to the
  existing date/category-priority actions) → `WorkerListScreen`.
- **`WorkerListScreen`** — searchable list (by name / employee id) of active workers. Each row
  shows name, `EMP####`, phone, profession, language, and a subtle "face enrolled" hint. Tap →
  edit. Pull-to-refresh. Styled with the Sunset palette like the dashboard.
- **`WorkerEditScreen`** — the registration form fields, **pre-filled** (name, profession,
  language, phone, username); a **Save** (PATCH) and a **Deactivate** button behind a
  confirmation dialog. A **Reset PIN** field left blank = unchanged; **re-capture face** is
  optional (blank = keep the existing face).

### Reuse

- Field widgets + validators from `RegistrationScreen`; `FaceCaptureScreen` for re-capture;
  `GradientButton` / `Card` / palette from the recent UI work.

## 6. Edge cases

- Deactivating the manager → blocked (400).
- Username uniqueness on edit (excluding the worker themselves; checked against all users so a
  deactivated worker's username isn't silently reused).
- Deactivating a worker → their face/PIN login stops immediately (auth skips inactive users),
  while their existing requests still render on the dashboard (history preserved).
- Blank PIN on edit keeps the old PIN; skipping re-capture keeps the old face.
- Reactivation is **out of scope** for this change (a deactivated worker drops off the list).

## 7. Security note

`/api/workers` is **open** today (manager auth is app-side only), and these new endpoints match
that. A real deployment should gate worker admin behind manager authentication — out of scope
for this change, flagged as a known limitation.

## 8. Testing

- **Backend:** list returns only active workers; update changes fields, re-hashes a new PIN,
  enforces username uniqueness (409) and rejects editing a manager (400); deactivate flips
  `active` to false, is manager-protected (400), and 404s on a missing id; a deactivated worker
  is no longer matched by `authenticateByFace` / `authenticate`.
- **App:** `flutter analyze` clean; existing tests stay green (widget tests optional).

## 9. Implementation order

1. Backend: repo methods → `WorkerUpdateRequest` → `UserService` list/update/delete →
   controller endpoints → tests.
2. App: `BackendService` methods → `WorkerListScreen` → `WorkerEditScreen` → manager-home card.
3. Polish: search, confirmation dialog, empty/error states.

---

## Confirmed decisions

1. **Delete = soft-delete (deactivate).** Deleting flips an `active` flag to false: face/PIN
   login stops, the worker drops off the list, but their request history is preserved. No
   request rows are touched. Reactivation is out of scope here.
2. **Editable fields:** name, profession, language, phone, **username** (uniqueness-checked),
   **reset PIN** (blank = keep), and **re-capture face** (blank = keep). Employee ID is
   read-only.
3. **Entry point:** a **"Manage workers" app-bar action in the dashboard** (not a home card).
