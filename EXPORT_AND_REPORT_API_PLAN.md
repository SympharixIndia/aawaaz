# Dashboard Excel Export + Date-Range Report API — Implementation Plan

Two related additions for the manager:

1. **Date-range report API** — `GET` tickets between a **from** and **to** date, with each ticket's
   created time, last-updated time, and current status.
2. **Export to Excel** — a dashboard button that downloads **employee details + their ticket
   queries** as an `.xlsx` workbook.

They share the same data (and the same date-range filter), so they're planned together.

## 1. Current state (what we build on)

- `GET /api/requests` today takes a **single** `?date=YYYY-MM-DD` (plus `status`, `categoryKey`,
  or `workerId`). See [`RequestController`](aawaaz-backend/src/main/java/com/sympharix/aawaaz/web/RequestController.java).
- `RequestRepository` **already has a range query**:
  `findByCreatedAtGreaterThanEqualAndCreatedAtLessThan(start, end)` — used for the single-day view.
- `RequestResponse` **already carries everything the report needs**: `id`, worker name /
  `employeeId` / phone, `categoryKey`, `urgency`, `status`, `originalText`, `translatedText`,
  `managerComment`, `managerCommentTranslated`, `commentedAt`, **`createdAt`**, **`updatedAt`**,
  `notifiedAt`.
- Workers: `GET /api/workers` (active) → `UserResponse` (`employeeId`, name, phone, language,
  profession).
- Day boundaries use the IST zone (`app.timezone`, default `Asia/Kolkata`).
- Backend build is **Maven**; no Excel library yet.

So most of the plumbing exists — this is mostly a **range filter + a new export endpoint + a button**.

---

## 2. Feature 1 — Date-range report API

### Endpoint
Extend the existing listing (no breaking change):

```
GET /api/requests?from=YYYY-MM-DD&to=YYYY-MM-DD[&status=…][&categoryKey=…]
```

- When **both** `from` and `to` are present → return every ticket created in that range.
- When they're absent → current behavior (single `date` / all) is unchanged.
- Response is the existing `RequestResponse[]`, which already includes **createdAt, updatedAt,
  status, commentedAt, notifiedAt** — i.e. "when created, when updated, current status" per ticket.

### Semantics
- **Filter basis:** `createdAt` within `[from 00:00 IST, (to + 1 day) 00:00 IST)` — inclusive of
  both days. Reuses the existing repository range method + the IST zone already in
  `RequestService`.
- **Sort:** category priority then newest (same as the dashboard) for consistency.
- **Validation:** `from` and `to` required together; `from ≤ to` else **400**. (Optional: cap the
  span, e.g. ≤ 1 year, to bound the payload.)

### Changes
- `RequestService` — add `listRange(from, to, status, categoryKey)` (or overload `list`), computing
  the two `Instant` bounds from the IST zone and reusing the existing repo range finder.
- `RequestController.list` — accept `from` / `to` params; route to the range path when present.

### Tests
- Tickets spanning multiple days are all returned; tickets outside the range are excluded.
- `status` / `categoryKey` still filter within a range.
- `from > to` → 400; `from`/`to` only valid as a pair.

---

## 3. Feature 2 — Export to Excel

### Where it's generated
**On the backend, with Apache POI**, returned as a file download. This is robust, works from both
the app and a plain browser, and reuses the range query. (Client-side Excel generation in Flutter
is clunky on an Android kiosk and duplicates the data shaping — not recommended.)

### Endpoint
```
GET /api/export/requests.xlsx?from=YYYY-MM-DD&to=YYYY-MM-DD
→ 200, Content-Type: application/vnd.openxmlformats-officedocument.spreadsheetml.sheet
       Content-Disposition: attachment; filename="aawaaz-export-YYYYMMDD.xlsx"
```

### Workbook structure (two sheets)
- **Workers** — Employee ID · Name · Phone · Profession · Language · Active
- **Tickets** — Ticket # · Employee ID · Worker Name · Category · Urgency · Status ·
  Request (original) · Request (English) · Manager reply · Reply (worker language) ·
  Created At · Updated At · Commented At · Worker notified

Header row **bold + frozen**; timestamps rendered in IST in a readable format; `Employee ID` ties
the two sheets together (HRMS-friendly).

### Scope of the export
- **Tickets sheet:** the `from`/`to` range (reuses Feature 1).
- **Workers sheet:** all **active** workers (so the roster is complete), or only those appearing in
  the range — see Open decisions.

### Dependency
- Add `org.apache.poi:poi-ooxml` to `aawaaz-backend/pom.xml`.

### New backend pieces
- `ExcelExportService` — builds the `Workbook` from the range tickets + workers, writes to a byte
  stream.
- `ExportController` — `GET /api/export/requests.xlsx` → streams the workbook with the download
  headers.

### App (manager dashboard)
- An **"Export to Excel"** app-bar action (download icon) next to "Manage workers".
- A small **from/to date-range picker** (default = the currently selected dashboard day).
- The app calls the endpoint, receives the bytes, writes a temp file, and opens/shares it via the
  OS (needs a share/open package, e.g. `share_plus` or `open_filex`). On **web**, trigger a normal
  browser download instead.

---

## 4. How these relate (and to the HRMS discussion)

- The **range API** is the first concrete piece of the "REST-pull" HRMS integration tier; the
  **Excel export** is the "Tier 0 export" offering. Good, shippable stepping stones toward sync.

---

## 5. Open decisions (recommended defaults in **bold**)

1. **F1 endpoint** — **extend `GET /api/requests` with `from`/`to`** (no new path). *Alt:* a separate
   `GET /api/requests/report`.
2. **F1 filter basis** — **by `createdAt` in range.** *Alt:* also include tickets *updated* in range.
3. **F2 generation** — **backend (Apache POI) download.** *Alt:* client-side in Flutter.
4. **F2 structure** — **two sheets (Workers + Tickets).** *Alt:* one flat joined sheet.
5. **F2 Workers scope** — **all active workers.** *Alt:* only workers with tickets in the range.
6. **Export range in the app** — **a from/to picker (default = selected day).** *Alt:* just the
   current day.

---

## 6. Notes / prerequisites

- **Persistence:** the DB is in-memory (resets on restart), so historical exports/reports only cover
  the current run. A durable DB is the real prerequisite for meaningful history (tracked separately).
- **Auth:** these endpoints stay open like the rest of the API (manager auth is app-side only) —
  noted as a known limitation, not fixed here.

## 7. Implementation order

1. **F1** — range params on `GET /api/requests` → `RequestService.listRange` → tests.
2. **F2** — POI dependency → `ExcelExportService` → `ExportController` → tests.
3. **App** — export button + from/to picker + file download/share; web fallback.

## 8. Testing

- **Backend:** range listing (multi-day, exclusions, filters, `from>to`→400); export returns a valid
  non-empty `.xlsx` with the right content-type and the two expected sheet names.
- **App:** `flutter analyze` clean; existing tests green; manual export check on device.
