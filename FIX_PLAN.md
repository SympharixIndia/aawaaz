# Aawaaz — Engineering Fix Plan (finalize / fine-tune, 6 Dec 2026)

Grounded in the actual code (file + function references below), not guesses. **Constraint from
the team: Sarvam stays the primary engine for STT (and TTS). Device STT/TTS is kept only as an
emergency fallback when Sarvam is unreachable — never the strategy.**

Priority: **P0** = wrong/broken result reaches the worker · **P1** = how slow it feels · **P2** = polish.

| # | Issue | Priority |
|---|---|---|
| 1 | Spoken ticket number in a sentence not parsed | **P0** |
| 2 | Manager reply mistranslated ("leave" → पत्तियाँ) | **P0** |
| 3 | Long delay after speaking | **P1** |
| 4 | A failed number step restarts the whole conversation | **P1** |
| 5–8 | Re-greeting, confirm rewording, on-screen hint, "Listening…" label | **P2** |

---

## 1. Spoken ticket number not parsed (P0)

**Exact root cause** — `aawaaz-mobile/lib/services/spoken_number.dart`, `parseSpokenTicket()`:
- The Hindi/Bengali digit words **are present** (`एक→1`, `दो→2`, …). The bug is step 3:
  ```dart
  for (final t in tokens) {
    final d = _wordDigits[t];
    if (d == null) return null;   // ← bails on the FIRST non-number word
    buf.write(d);
  }
  ```
  For *"मेरा टिकट नंबर है एक"* it hits `return null` at *"मेरा"*. It only works when the input is
  **entirely** digit-words (e.g. "एक" alone, "दो चार सात").
- The tokenizer `split(RegExp(r'[\s,.\-/]+'))` does **not** include the Devanagari danda `।` (U+0964)
  or `॥`, so STT output *"एक।"* becomes the token `"एक।"` and never matches `"एक"`.
- Why digits worked: *"...है 1।"* takes the earlier digit path (step 2 extracts `1`); the word path
  is never reached.

**Fix (two layers).**

*Layer 1 — make `parseSpokenTicket` extract numbers from a sentence (small, offline):*
1. Add sentence punctuation incl. the danda to the tokenizer: `RegExp(r'[\s,.।॥?!;:\-/]+')`.
2. Change step 3 to **collect** digit-words and **skip** unknown words (don't bail):
   ```dart
   final buf = StringBuffer();
   for (final t in tokens) {
     final d = _wordDigits[t];
     if (d != null) buf.write(d);   // skip non-number words instead of returning null
   }
   return buf.isEmpty ? null : int.tryParse(buf.toString());
   ```
   → *"मेरा टिकट नंबर है एक"* → `1`; *"टिकट दो चार सात"* → `247`.
3. (Optional) add compound words (`बयालीस→42`, `তেতাল্লিশ→43`) if workers say two-digit ids as a
   single word — digit-by-digit maps don't cover those.

*Layer 2 — Sarvam-first backstop (robust across phrasing/compound numbers):*
- For the "tell me your ticket number" step, send the utterance through the **intent LLM's number
  extraction** — `/api/intent` already returns `ticketNumber` and the LLM parses natural-language
  numbers well across hi/bn/en. Use `parseSpokenTicket` as the offline fallback.
- This removes the need to grow the word map and handles compound numbers.

**Effort:** Layer 1 = S; Layer 2 = S (reuse `/api/intent`). **Risk:** low.

---

## 2. Manager reply mistranslated — "leave" → पत्तियाँ (P0)

**Exact root cause** — `aawaaz-backend/.../service/RequestService.java`, `update()`:
```java
r.setManagerCommentTranslated(
    translation.translate(req.managerComment(), managerLang, workerLang));
```
`translation` is `SarvamTranslationService` → Sarvam `/translate`. With no domain context, the
model picks the wrong sense of the ambiguous English word "leave(s)" (holiday vs foliage) →
*"पत्तियाँ"*. The worker→English direction (hi/bn → en) doesn't hit this and is fine.

**Fix (Sarvam-first).** Translate the **manager reply** (manager-lang → worker-lang only) via the
**Sarvam chat LLM** (sarvam-105b, already integrated in `IntentService`) with a short
domain/glossary system prompt, e.g.:
> "Translate this short reply from a factory manager to a worker into {lang}. It is a workplace/HR
> message: 'leave/leaves' means **holiday (छुट्टी)**, not foliage; 'advance' = salary advance;
> 'shift' = work shift. Output only the translation."

- Add a dedicated method (e.g. `ReplyTranslationService.translate(text, from, to)` or a
  `translateReply()` on the existing service) used **only** for the reply path in `update()`.
- Keep `/translate` for worker→English and as the **fallback** if the LLM call fails.
- This runs when the **manager saves a reply** — not during the live kiosk turn — so its latency
  is irrelevant to the worker's wait.

**Effort:** M. **Risk:** low.

---

## 3. Long delay after speaking (P1) — keep Sarvam STT

**Exact root causes** — `aawaaz-mobile/lib/services/voice_service.dart` `recordUtterance()` +
`aawaaz-mobile/lib/screens/kiosk_screen.dart` (`_listenFor = 20s`, `_pauseFor = 1.5s`):
- **(a) Over-long / unreliable recording.** The kiosk records with `maxDuration = _listenFor = 20s`
  and ends the turn via a **fixed `-35 dBFS` amplitude threshold**:
  ```dart
  if (amp.current > loudnessDb) { spoke = true; lastLoud = now; }   // loudnessDb = -35
  if (spoke && now.difference(lastLoud) >= pauseFor) break;
  ```
  In a real room the fixed threshold is wrong (ambient noise near −40…−50 dBFS; soft speech can be
  below −35). If ambient noise stays above −35, `lastLoud` keeps refreshing → the clip runs toward
  the full **20s**. A longer clip then makes the **upload + Sarvam STT slower** (time scales with
  audio length). This is the main reason "Listening…" dominates the recording.
- **(b) Two sequential Sarvam round-trips per turn.** `_listenRaw` → `/api/stt` (Sarvam STT), then
  `_classify` → `/api/intent` (Sarvam LLM; **sarvam-105b is large/slow**). Both are phone→backend→
  Sarvam.

**Fixes (all keep Sarvam as the engine):**

**A. Robust, bounded endpointing — definite win, no new API.**
   - Lower `maxDuration` 20s → **~9s** (bounds worst case).
   - Replace the fixed −35 dBFS VAD with a **relative noise-floor VAD**: measure ambient level for
     the first ~300–400 ms, set the speech threshold = `noiseFloor + ~12 dB`, mark `spoke` above it,
     and end **~1.0–1.2 s** after it drops back. Now the recording ends promptly after the worker
     stops, regardless of room noise → shorter clips → faster STT.

**B. One "turn" endpoint — removes a round-trip.**
   - Add `POST /api/voice/turn { audioBase64, languageCode }` that does **STT then intent
     server-side** and returns `{ text, intent, ticketNumber, requestText, category }`. The app
     makes **one** call instead of two sequential ones; the two Sarvam calls run backend-side
     (faster than phone-mediated). `/api/stt` and `/api/intent` can remain for other uses.

**C. Intent rule-first, LLM-assist — cuts the LLM hop on the common path.**
   - The backend already has an instant keyword classifier (`IntentService.classifyByRules`). For a
     clear rule hit (status keyword, a number, an obvious request) return immediately and derive the
     category from rules/on-device; call the sarvam-105b LLM **only** when rules are ambiguous or for
     nuanced category. Removes ~2–4 s of LLM latency from most turns while keeping the LLM where it
     helps. (Tunable flag: always-LLM vs rule-first.)

**D. Sarvam Streaming STT — CONFIRMED available; the primary latency fix.**
   Sarvam offers a realtime STT WebSocket (verified in their docs, Dec 2026):
   - URL `wss://api.sarvam.ai/speech-to-text-realtime/ws`, model **`saaras:v4`** (default), auth
     via the same **`api-subscription-key`** header.
   - Languages include **hi-IN, bn-IN, en-IN**. Audio: **16 kHz, linear16, mono**, base64 chunks
     (`{"event":"audio_input","audio":"<base64>"}`).
   - Returns **partial transcripts** (`transcript.partial`) live and `transcript.final`.
   - **Server-side VAD** (`vad.speech_start` / `vad.speech_end`, tunable `silence_duration_ms`
     etc.) — this *replaces our fragile −35 dBFS endpointing entirely*.
   The app streams mic audio as the worker talks; the server detects end-of-speech and returns the
   final transcript almost immediately. This removes both the "record 20 s then upload" delay and
   the bad VAD. Stays 100 % Sarvam. **This supersedes (A)** — (A) remains only as the fallback path
   if the socket can't connect.

**E. Perceived latency.** Switch to the "processing…" (thinking) state the instant speech ends.

**Recommended order:** **D (streaming STT) is the primary fix** + **C (rule-first intent)** → then
(B) can fold intent into the stream's final-transcript handler. (A) stays as the offline/fallback
recording path. (D) also makes the UI wave reactive to live partials.

**Note on TTS → see §9 (approved: move to Sarvam TTS).** Prompts are currently spoken with device
TTS (`flutter_tts`); this isn't part of the delay, but we're moving to Sarvam TTS for a
better/consistent Indian-language voice.

**Effort:** A = M, B = M, C = S, D = M (+verification). **Risk:** A/C low, B low, D medium.

---

## 4. A failed number step restarts the whole conversation (P1)

**Root cause** — `kiosk_screen.dart` `_handleStatus()`: if `parseSpokenTicket` returns null the
method returns silently → session ends → `_startScanning` → full re-greet. The worker must re-state
the intent and re-hear the prompt. (Log showed 3 full status sessions for one lookup.)

**Fix.** In `_handleStatus`, if the number isn't understood, **re-ask for just the number**
(speak a short "I didn't catch the number, please say it again", listen once or twice) before ending
the session. Pairs with #1. **Effort:** S. **Risk:** low.

---

## 5–8. Polish (P2)

- **5. Full re-greeting every turn** (`_runSession` greets with "Namaste {name}. {ask}"): for a
  repeat interaction by the same worker within a short window, use a **short greeting**
  ("हाँ, बताइए?") and/or drop the name. **S.**
- **6. Confirmation rewords the worker** — it confirms the LLM's cleaned `requestText`. Confirm using
  the worker's **original transcript** (still file the cleaned version). **S.**
- **7. On-screen hint ≠ spoken prompt** — the listening view always shows `p.ask`; show the
  **current** prompt (e.g. the ticket-number prompt) during that step. **S.**
- **8. "Listening…" is English** — localise it via the prompt set. **XS.**

---

## 9. Move TTS to Sarvam (approved)

Replace device `flutter_tts` with **Sarvam TTS** (Bulbul) for spoken prompts, key kept server-side
(as with STT/intent/translate):
- Add `POST /api/tts { text, languageCode }` → backend → Sarvam TTS → returns audio (base64) → the
  app plays it. Confirm the exact Sarvam TTS model/endpoint at build.
- Keep device `flutter_tts` as the **emergency fallback** (Sarvam unreachable).
- Mitigate the small pre-speak delay by **caching the fixed prompts** (greeting, confirm/closing)
  so repeated lines aren't re-synthesised each time.

**Effort:** M. **Risk:** low–medium (adds a call before speaking; caching + fallback contain it).

## Decisions / verifications needed before building

1. **#3-D Sarvam Streaming STT** — ✅ CONFIRMED available (`saaras:v4`, `/speech-to-text-realtime/ws`,
   server-side VAD). Adopt as the primary latency fix.
2. **#3-C intent rule-first** — ✅ approved (use the LLM only when rules are unsure / for category).
3. **#2 reply translation via chat LLM** — ✅ approved (Sarvam chat + domain prompt).
4. **TTS → Sarvam TTS** — ✅ approved (see §9); device TTS kept only as emergency fallback.

**All decisions are locked — no open questions remaining.**

## Suggested build batches

- **Batch A (P0 correctness):** #1 Layer 1 + #4 (re-ask) → #1 Layer 2 (LLM number) → #2 (reply
  translation via Sarvam chat + domain prompt).
- **Batch B (voice stack):** #3-D Sarvam **streaming STT** (primary) + #3-C **rule-first intent** →
  fold intent into the final-transcript handler (#3-B); (#3-A stays as the fallback recording path)
  → §9 **Sarvam TTS**.
- **Batch C (polish):** #5, #6, #7, #8.

## Verified working (don't regress)
Face login, greeting, raise-request → ticket creation, correct category (leave), yes/no, status
lookup when the number is a **digit**, V8 Employee ID (EMP0002) + phone field, branding.
