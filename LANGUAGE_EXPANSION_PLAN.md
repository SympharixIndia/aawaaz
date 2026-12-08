# Add Kannada, Tamil, Telugu & Odia — Implementation Plan

Adds **4 languages** — Kannada (`kn-IN`), Tamil (`ta-IN`), Telugu (`te-IN`), Odia (`od-IN`) —
alongside the existing Hindi (`hi-IN`), Bengali (`bn-IN`), English (`en-IN`). Motivated by a
**Bangalore** demo (Kannada is local; Tamil/Telugu/Odia cover the migrant factory workforce).

All voice flows (face login → greet → listen → intent → confirm → file / status-by-face →
decision callback) must work in the new languages.

## 1. Why these codes work with no pipeline change

STT (Sarvam `saaras`), TTS (`bulbul`), translate, and the chat LLM all take a `language_code`
that **flows straight through** the backend relays — Sarvam supports all four languages. So the
work is **localized content + a few per-language lists**, not architecture.

> ⚠️ **Odia code:** Sarvam documents Odia as **`od-IN`** (not the ISO `or-IN`). Using `od-IN`;
> worth a quick confirm against the current Sarvam dashboard.

## 2. Every place language is referenced (and the change)

### App (Flutter)
| File | Change |
|---|---|
| `lib/constants.dart` | Add 4 `AppLanguage` entries (native label + code) → shows in the register / edit dropdowns |
| `lib/l10n/prompts.dart` | Add 4 full `Prompts` entries — all ~22 spoken/on-screen strings translated |
| `lib/screens/kiosk_screen.dart` (`_yesNo`) | Add Yes/No words for the confirm step in the 4 languages |
| `lib/services/spoken_number.dart` | Add the 4 Indic numeral ranges + digit-words (so a spoken ticket number parses) |
| `lib/services/categorizer.dart` | Add a conservative set of offline category keywords (LLM is primary; this is the no-key fallback) |

### Backend
| File | Change |
|---|---|
| `resources/data.sql` | Add 4 `call_templates` rows (decision-call intro, `{ticket}` placeholder) |
| `service/ReplyTranslationService.java` | `languageName()` → add Kannada/Tamil/Telugu/Odia (used in the reply-translation prompt) |
| `service/IntentService.java` | System prompt: broaden "Hindi, Bengali, or English" → all seven; still returns `requestText` in the worker's language |

**No change needed:** `SarvamTranslationService` (codes pass through), `SttStreamHandler`
(`language_code` pass-through), TTS, the disposition parser (manager = English).

### Docs
- `README.md` — the "Languages" line → list all seven.

## 3. Flow-by-flow check (what proves each works)

- **Greet / listen / confirm / acknowledge** → driven by `Prompts.forLanguage(code)`; adding the 4
  entries covers the spoken + on-screen text. Yes/No words cover the confirm turn.
- **Intent + category** → the Sarvam LLM gets the worker's text and (now) a prompt that names the
  language; category still validated against the fixed keys. Offline fallback uses the new
  categorizer keywords.
- **Status-by-face** → the summary/`myStatus` strings come from `Prompts`; covered.
- **Reply read-back / translation** → `ReplyTranslationService` translates into the worker's
  language via the LLM (now with the proper language name); `SarvamTranslationService` passes the
  code through.
- **Decision callback** → `call_templates` row per language; the dialer plays it + the translated
  decision.

## 4. Scope / notes

- **Translations** are produced carefully, but for a **Bangalore demo a native glance over the
  Kannada** strings is recommended before presenting (the audience's own language).
- **Web bundle** (`resources/static/main.dart.js`) is a compiled artifact; the new languages reach
  the **Android app** immediately, but the browser build needs a `flutter build web` refresh
  (follow-up, not blocking — the kiosk is the Android app).
- **Manager disposition stays English** (unchanged).

## 5. Testing

- Backend: `./mvnw test` green; `call_templates` seeds for all 7 languages.
- App: `flutter analyze` clean; `flutter test` green; a prompts test asserting each new language
  resolves (and isn't silently the English fallback).

## 6. Order

1. App: constants → prompts → yes/no → numerals → categorizer.
2. Backend: data.sql → ReplyTranslationService → IntentService.
3. Docs + tests; analyze/test both sides.
