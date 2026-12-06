# Aawaaz — Fix Plan (device-testing feedback, 6 Dec 2026)

Prioritised plan for the issues found while testing the voice kiosk on-device (from the
conversation log + screen recording). Priorities:

- **P0** — breaks the experience / wrong result reaches the worker. Fix first.
- **P1** — major UX friction (how slow/painful it feels).
- **P2** — polish / consistency.

## Summary

| # | Issue | Priority | Effort | Needs a decision? |
|---|---|---|---|---|
| 1 | Spoken ticket number as a word (एक/दो) not understood → **silent** dead-end | **P0** | S–M | No |
| 2 | Manager reply mistranslated — "leave(s)" → "पत्तियाँ" (foliage) | **P0** | M | Approach choice |
| 3 | A failed step restarts the whole conversation | **P1** | S | No |
| 4 | Long delay after speaking ("Listening…" dominates) | **P1** | M | **Yes (STT engine)** |
| 5 | Full re-greeting (name and all) every interaction | **P2** | S | No |
| 6 | Confirmation rewords what the worker said | **P2** | S | No |
| 7 | On-screen hint doesn't match the spoken prompt | **P2** | S | No |
| 8 | "Listening…" label is in English | **P2** | XS | No |

---

## P0 — Fix first

### 1. Spoken number word not understood + silent failure
**Symptom.** Worker said *"मेरा टिकट नंबर है **एक**"* (one, as a word) → no action, kiosk silently
reset and re-greeted. Saying *"**1**"* (digit) worked.

**Root cause.**
- `parseSpokenTicket` handles ASCII / Devanagari / Bengali **digits** and English number-words,
  but **not Hindi/Bengali number words** (एक, दो, …/ এক, দুই, …), which is exactly what the STT
  returns for spoken numbers in those languages.
- When parsing fails, the status flow returns silently (no prompt) and the session ends.

**Fix.**
1. Extend `parseSpokenTicket` with **Hindi + Bengali number-word maps** (0–~100 is plenty for
   ticket ids; support units + tens + "सौ/শো" if easy).
2. As a stronger backstop, let the **LLM/intent also return the ticket number** from the
   number utterance (it already parses numbers well) — fall back to `parseSpokenTicket`.
3. On an un-parseable number, **re-ask once** ("मुझे नंबर समझ नहीं आया, कृपया दोबारा बोलिए")
   instead of silently resetting (ties into #3).

**Effort.** S for the word-map; M if we also route numbers through the LLM. **Risk:** low.

### 2. Manager reply mistranslated ("leaves" → foliage)
**Symptom.** Resolved ticket read back *"पहले ही इतनी **पत्तियाँ** ली हैं…"* — पत्तियाँ = tree
leaves, not holiday *leave*.

**Root cause.** The manager writes the reply in English; Sarvam `/translate` picks the wrong
sense of the ambiguous word "leave(s)" when translating to the worker's language.

**Fix (pick one).**
- **(a) Recommended — translate replies via the LLM with domain context.** Use the Sarvam chat
  model for the manager-reply translation with a short system hint ("translate this workplace/HR
  message; 'leave' = holiday/छुट्टी, not foliage"). Reuses the existing chat integration; keeps
  `/translate` for the worker→English direction.
- (b) Lightweight glossary pre/post-process on the reply (map "leave/leaves" to the HR sense)
  before `/translate`.
- (c) Also acceptable: let managers reply in the worker's language (but they read English, so
  this doesn't fully solve it).

**Effort.** M. **Risk:** low–medium (LLM latency on the reply path, but it's manager-side, not
the live kiosk turn).

---

## P1 — Major UX

### 3. A failed step restarts the whole conversation
**Symptom.** When the ticket number wasn't understood, the worker had to re-approach, hear the
full greeting again, re-say "I want to ask about my ticket", and re-hear "tell me your number."
The log shows **three full status sessions** for one lookup.

**Fix.** In the status flow, if the number isn't understood, **re-ask for just the number**
(loop once or twice with a short prompt) before ending the session. Pairs with #1.3.

**Effort.** S. **Risk:** low.

### 4. Long delay after speaking (latency)
**Symptom.** In the video the **"Listening…" screen dominates**; in the log, greeting → heard is
**~26–30s per turn**. The worker waits, unsure if it heard them.

**Root cause.** The Sarvam cloud path is two sequential round-trips per turn: record → upload →
**Sarvam STT**, then **Sarvam intent LLM**. Inherent to cloud STT.

**Fix — needs a decision on the STT engine:**
- **(a) Recommended — device-first STT with Sarvam backup.** Use the phone's on-device STT
  (streams, returns instantly when the worker stops) as the primary; fall back to Sarvam only if
  the device engine returns nothing. Cuts ~2–3s per turn (removes the upload round-trip). This is
  the single biggest latency win. *(Previously deferred — re-raising because latency is now the
  top "feel" complaint.)*
- (b) Keep Sarvam STT but tighten edges: shorter end-of-speech pause, a crisper "processing…"
  visual so the wait feels intentional. Small gains only.

**Effort.** M (hybrid already partly exists — it's the fallback today; this flips the priority).
**Risk:** low (device STT was accurate for Hindi/Bengali in earlier traces). **Decision needed.**

---

## P2 — Polish

### 5. Full re-greeting every interaction
Each turn opens with *"Namaste Biswanath Saha. कृपया बताइए…"*. **Fix:** for a repeat interaction
by the same worker within a short window, use a **short greeting** ("हाँ, बताइए?") and/or drop the
name. **Effort:** S.

### 6. Confirmation rewords the worker's words
Heard *"मैं कल दो दिन का छुट्टी लेना चाहता हूँ"* → confirmed *"कल दो दिन की छुट्टी लेनी है"* (LLM
cleaned it). **Fix:** confirm using the worker's **original transcript**, not the LLM's rewritten
text (still file the cleaned version if desired). **Effort:** S.

### 7. On-screen hint ≠ spoken prompt
During the ticket-number step the screen still shows *"कृपया बताइए आपको क्या चाहिए।"*. **Fix:**
show the **current** prompt (ticket-number prompt) on the listening screen. **Effort:** S.

### 8. "Listening…" label in English
Everything else is in the worker's language. **Fix:** localise the "Listening…" label (add to the
prompt set). **Effort:** XS.

---

## Suggested sequence

1. **Batch A (P0 correctness):** #1 (number words + re-ask) → #3 (don't restart on a failed step,
   shares the re-ask logic) → #2 (reply translation).
2. **Batch B (latency decision):** confirm the STT-engine choice for #4, then implement.
3. **Batch C (polish):** #6, #7, #8, #5 — small, can go together.

## Decisions needed before building

- **#4 STT engine:** device-first-with-Sarvam-backup (recommended, fastest) vs keep Sarvam-first?
- **#2 reply translation:** LLM-with-domain-context (recommended) vs glossary pre-process?

## Verified working (for context — don't regress)
Face login, greeting, raise-request → ticket creation, correct category (leave), yes/no, status
lookup when the number is a digit, V8 Employee ID (EMP0002) + phone field, and the branding.
