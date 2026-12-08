# Knowledge Base (voice Q&A over the manager's documents) — Implementation Plan

Adds a **third worker intent** alongside *raise a request* and *check status*: **ask a question**.
A manager uploads **documents (PDF)** and **FAQs** from the dashboard; a worker can then ask —
by voice, in their own language — things like *"Is 25th December a holiday?"* or *"How many days
of leave do I get?"*, and the kiosk answers **only from the manager's own material**.

Built as a **lightweight, in-backend RAG** that reuses the exact pattern Aawaaz already trusts for
face login: turn content into vectors, store them in a table, and answer by **cosine (dot-product)
match** — no external vector DB, no new infrastructure. The vector maker is **Sarvam's embeddings
API** (text → 768-dim) instead of the face server (photo → 512-dim).

## 1. Decisions (locked)

| Decision | Choice |
|---|---|
| v1 scope | **FAQs *and* PDFs** (manager types Q/A pairs **and** uploads PDFs) |
| Storage | **In-memory** (H2 `h2:mem`, same as workers/tickets/face embeddings) — resets on restart; manager re-uploads. See [§8](#8-persistence-note-easy-toggle-later) for the one-line persist toggle. |
| Answering | **Strictly grounded.** Below the match threshold → kiosk says it doesn't know and **offers to raise a ticket**. No guessing at holidays/rules by voice. |
| Vector source | **Sarvam embeddings** (EmbeddingGemma 2, 768-dim, serverless, same API key, billed per token) |
| PDF → text | **Sarvam Document AI — Parse** (async job: create → upload → start → poll → download) |
| Answer synthesis | **Sarvam chat LLM** (`sarvam-m`) over the retrieved chunks, then translate + TTS in the worker's language |

## 2. The pattern (mirrors face recognition)

| Face recognition (today) | Knowledge base (this plan) |
|---|---|
| Photo → **512-float** vector (Python face server `/embed`) | Text chunk → **768-float** vector (Sarvam embeddings) |
| Stored in `users.face_embedding` (CSV `@Lob`) | Stored in **`kb_chunk.vector`** (CSV `@Lob`) |
| Probe = login photo's vector | Probe = worker's **question** vector |
| 1:N dot-product vs every worker, best ≥ `0.40` | 1:N dot-product vs every chunk, **top-K** ≥ threshold |
| Returns the matched worker | Returns top chunks → LLM turns them into a spoken answer |

Reused as-is: the cosine helper (`FaceService.similarity` is a plain dot product on L2-normalized
vectors) and the CSV serialize/parse idea (`toCsv`/`fromCsv`). Embeddings from Sarvam are
L2-normalized, so the same dot-product match applies.

## 3. Data model (new JPA entities, in-memory H2)

**`kb_document`** — one row per upload.

| Column | Notes |
|---|---|
| `id` | identity |
| `title` | filename (PDF) or a short label (FAQ) |
| `type` | `PDF` \| `FAQ` |
| `status` | `PROCESSING` \| `READY` \| `FAILED` (PDFs start `PROCESSING`; FAQs are `READY` at once) |
| `error` | nullable; failure reason shown on the dashboard |
| `chunk_count` | filled when `READY` |
| `created_at` | UTC |

**`kb_chunk`** — many rows per document (the analogue of `face_embedding`).

| Column | Notes |
|---|---|
| `id` | identity |
| `document_id` | FK → `kb_document` |
| `text` | the chunk of text (what gets shown to the LLM) |
| `vector` | `@Lob` CSV of 768 floats (the embedding) |

Schema seeded via `schema.sql` (no `data.sql` rows — the KB starts empty). `ddl-auto=none`
today, so add the two `CREATE TABLE`s to `schema.sql`.

## 4. Backend

### New endpoints

| Method & path | Purpose |
|---|---|
| `POST /api/kb/documents` (multipart) | Upload a PDF. Saves `kb_document(PROCESSING)`, returns `{id,status}`, parses+embeds **async**. |
| `POST /api/kb/faqs` | Add a FAQ `{question, answer}`. Embeds immediately → one `kb_chunk`, `READY`. |
| `GET /api/kb/documents` | List documents + status + chunk count (manager dashboard). |
| `DELETE /api/kb/documents/{id}` | Remove a document and its chunks. |
| `POST /api/kb/ask` | `{text, language}` → grounded answer. Body: `{answer, grounded:boolean, sources:[…]}`. `grounded:false` ⇒ kiosk offers a ticket. |

### New services

| Service | Responsibility |
|---|---|
| `KnowledgeService` | Orchestrates ingest (parse → chunk → embed → store) and `ask` (embed question → top-K cosine → LLM → answer). Owns the grounding threshold. |
| `SarvamEmbeddingService` | `embed(text) → double[]` via Sarvam embeddings. 503/empty → caller degrades (see [§6](#6-fallbacks-no-key--service-down)). |
| `DocumentParseService` | PDF bytes → plain text via Sarvam Parse (async job: create → upload → start → poll → download). |
| *(chunking)* | Helper: split parsed text into ~300–500 token chunks on paragraph/heading boundaries, small overlap. |

Reuse: `IntentService` (add the new intent), `ReplyTranslationService` + `TtsService`
(answer read-back in the worker's language), `AsyncConfig` (background ingest), the cosine
helper from `FaceService` (or lift it into a small shared util).

### Intent change

`IntentService` gains **`ASK_QUESTION`** (a.k.a. knowledge query) beside `RAISE_REQUEST` /
`CHECK_STATUS`. The LLM is primary (it already classifies intent); offline keyword fallback adds
a conservative set of question signals ("is", "kitne", "holiday", "chhutti kab", etc.) — but when
unsure it is safe to route to `RAISE_REQUEST` (worker can still file a ticket).

## 5. App (Flutter)

**Manager dashboard — a "Knowledge base" section**
- Add FAQ (question + answer) → `POST /api/kb/faqs`.
- Upload PDF (file picker) → `POST /api/kb/documents` → card shows **Processing… → Ready (N chunks)**
  via polling/refresh, or **Failed** with the reason.
- List + delete documents/FAQs.

**Kiosk — the ask-a-question branch**
- After face login, if intent resolves to `ASK_QUESTION`: `POST /api/kb/ask` with the transcript +
  the worker's language.
- `grounded:true` → **speak the answer** (TTS) and show it on screen.
- `grounded:false` → speak *"I don't have that information — shall I raise a request to your
  manager?"* and drop into the existing raise-a-request confirm flow.
- New `Prompts` strings for all 7 languages (the "don't know / raise a ticket?" line, an on-screen
  "Answer" label) — same `Prompts.forLanguage` mechanism as everything else.

## 6. Fallbacks (no key / service down)

Consistent with the rest of Aawaaz — the kiosk never hard-fails:

| Piece | Fallback |
|---|---|
| Sarvam embeddings unavailable | Ingest marks the document `FAILED`; `ask` returns `grounded:false` (→ offer a ticket). |
| Sarvam Parse unavailable | Upload marks the document `FAILED` with a clear reason; FAQs still work (no Parse needed). |
| Chat LLM unavailable | Return the single best chunk verbatim as the answer (still grounded), or `grounded:false` if below threshold. |
| Translation / TTS off | Existing fallbacks (plain text / device TTS), as today. |

## 7. Flow-by-flow (what proves each works)

- **Upload PDF** → `kb_document(PROCESSING)` → Parse → chunk → embed → `kb_chunk` rows → `READY`.
- **Add FAQ** → one `kb_chunk`, `READY` immediately.
- **Ask (hit)** → question embedded → top-K chunks ≥ threshold → LLM answer → translate + TTS.
- **Ask (miss)** → best < threshold → `grounded:false` → kiosk offers a ticket (no hallucinated answer).
- **Delete** → document + its chunks gone; future asks no longer match them.

## 8. Persistence note (easy toggle later)

Per the locked decision, v1 is **in-memory** (`jdbc:h2:mem:aawaaz`) — the KB resets on restart,
just like tickets and face embeddings, so a manager re-uploads after a restart. Because `kb_document`
/ `kb_chunk` are ordinary JPA entities, making the KB survive restarts is the **same one-line switch**
noted for the rest of the app — point the datasource at a file and let it keep the schema:

```
spring.datasource.url=jdbc:h2:file:./data/aawaaz;DB_CLOSE_DELAY=-1
```

No change to the KB logic itself. Left out of v1 on purpose.

## 9. Grounding threshold

Like the face `match-threshold` (`0.40`), the KB uses a cosine cutoff (`kb.match-threshold`,
config-driven) below which a question is treated as **unanswered** → offer a ticket. Tuned on
device against the demo documents, exactly as the face threshold was.

## 10. Testing

- Backend `./mvnw test` green; new tests: chunking splits as expected; `ask` returns `grounded:false`
  when all chunks are below threshold; FAQ ingest creates exactly one chunk; `DELETE` removes chunks.
  (Sarvam calls mocked — assert orchestration + the grounding decision, not live embeddings.)
- App `flutter analyze` clean; `flutter test` green; a prompts test for the new strings in all 7
  languages (not silently the English fallback).

## 11. Out of scope (v1)

- Persistent storage (see [§8](#8-persistence-note-easy-toggle-later)).
- Non-PDF documents (DOCX/images) — Parse supports images later if needed.
- Re-ranking / advanced chunking — plain cosine top-K + paragraph chunks is enough for the demo.
- Per-worker or role-scoped knowledge — all workers share one knowledge base.

## 12. Order

1. Backend: entities + `schema.sql` → `SarvamEmbeddingService` → `KnowledgeService` (FAQ path first,
   end-to-end) → `DocumentParseService` + chunking (PDF path) → `IntentService` `ASK_QUESTION`.
2. App: dashboard KB section (FAQ, then PDF upload + status) → kiosk ask branch → `Prompts` strings.
3. Fallbacks, threshold tuning, tests; `analyze`/`test` both sides.
