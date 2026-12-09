# Full Web Kiosk Support — Implementation Plan

Make the Flutter app run the **complete voice + face kiosk** in a browser, not just the current
"limited preview." Today the full experience is Android-only; this plan removes that limitation
while keeping the **Android behavior byte-for-byte unchanged**.

> **Audience:** an implementing engineer or AI agent. This document is self-contained — it states
> the current code, the root causes, the target design, and a file-by-file plan. No code is written
> here; implement in a follow-up.

---

## 1. Goal & non-goals

**Goal:** a worker can walk up to the app **running in a browser** (e.g. Chrome in kiosk mode on a
tablet/mini-PC on the same LAN as the backend) and complete the real flow — **face login → spoken
greeting → speak a request → confirm → ticket**, plus check-status — the same as on Android.

**Non-goals (v1 of this work):**
- No change to the Android app's behavior or its code path (see [§3](#3-hard-constraint-android-must-not-change)).
- No change to the Java backend or the Python face server (they are already web-compatible).
- No liveness/anti-spoofing (same scope as Android today).

---

## 2. Current state (facts, with references)

The app **compiles** for web and serves a UI, but the kiosk's face + voice loop does not work in a
browser. Why, exactly:

### 2.1 The one hard blocker — ML Kit face presence
On-device "is a face present?" detection uses **`google_mlkit_face_detection`**, which wraps native
Android/iOS ML Kit and has **no web implementation**.

- Dependency: `google_mlkit_face_detection` in [`aawaaz-mobile/pubspec.yaml`](aawaaz-mobile/pubspec.yaml).
- Usage, all in [`aawaaz-mobile/lib/screens/kiosk_screen.dart`](aawaaz-mobile/lib/screens/kiosk_screen.dart):
  - import (line ~9), `FaceDetector? _faceDetector` (line ~85), construction (lines ~102–103),
    `close()` (line ~122).
  - `_onFrame(CameraImage)` (line ~261): throttled per-frame detect; on `faces.isNotEmpty` →
    `_engage()`.
  - `_engage()` (line ~293): stops the stream, `takePicture()`, base64-encodes, calls
    `backend.faceLogin(...)` → `POST /api/auth/face`; `200` → `_runSession(user)`, `401` → "register
    with your manager", else resume scanning.
  - `_fallbackTick()` (line ~286): already exists — engages on a timer when the image stream is
    unavailable. **This is the hook the web path mirrors.**

On web, `FaceDetector`/`processImage` throw (missing plugin), so presence never fires → no login.

### 2.2 Two browser policies (platform rules, not bugs)
1. **Secure context:** `getUserMedia` (camera + mic) only works over **HTTPS** or `localhost`.
   A plain `http://<LAN-IP>` page **cannot** open the camera/mic. The preview is served over http,
   so capture silently fails.
2. **Autoplay policy:** browsers block audio playback until a **user gesture**. A hands-free kiosk
   cannot auto-greet on page load; it needs **one initial tap** to "unlock" audio, after which it
   can speak freely for the session.

### 2.3 What already works on web (do not rebuild)
Because these are backend-relayed or web-supported, the rest of the pipeline is web-capable:
| Capability | Why it works on web |
|---|---|
| Camera capture | `camera` has a web backend (`getUserMedia`) → still frame → base64 → `/api/auth/face`. |
| Microphone | `record` supports web (MediaRecorder). |
| Streaming STT | It's a **WebSocket to the backend** (`/ws/stt`) → works in a browser. |
| TTS playback | Sarvam TTS via backend → base64 WAV → `audioplayers` (web-supported). |
| API base URL | [`lib/config/api_config.dart`](aawaaz-mobile/lib/config/api_config.dart) already uses `Uri.base.origin` on web (`kIsWeb`). |

The **face *match*** itself is done by the Python face server (`POST /embed`, returns `422` for
no/multiple faces) + the backend's 1:N cosine — both platform-agnostic.

---

## 3. Hard constraint: Android must not change

The Android face-presence path (ML Kit) must remain **exactly as today**. Therefore the
implementation must use **conditional imports / platform-specific files**, NOT inline
`if (kIsWeb) …` branches threaded through `kiosk_screen.dart`.

- ML Kit must not be imported into the web build (it would fail to compile/resolve).
- The Android implementation file keeps the current ML Kit code verbatim (moved, not rewritten).
- Only web-specific behavior lives in the web file.

This isolation is the single most important design rule in this plan.

---

## 4. Target architecture

Introduce a small **`FacePresence` abstraction** that the kiosk talks to, with two
implementations selected at **compile time** by conditional import.

```
lib/kiosk/face_presence/
  face_presence.dart          # abstract interface + conditional export
  face_presence_mobile.dart   # Android/iOS: ML Kit (current code, moved here)
  face_presence_web.dart      # Web: no ML Kit (see §5 for the detection strategy)
  face_presence_stub.dart     # compile stub for unsupported targets
```

**Interface (sketch — not final code):**
```dart
abstract class FacePresence {
  Future<void> start(CameraController controller, void Function() onFacePresent);
  Future<void> stop();
  void dispose();
}
FacePresence createFacePresence(); // resolved via conditional import
```

Conditional export pattern in `face_presence.dart`:
```dart
export 'face_presence_stub.dart'
    if (dart.library.io)   'face_presence_mobile.dart'   // Android/iOS
    if (dart.library.html) 'face_presence_web.dart';     // Web
```

`kiosk_screen.dart` then:
- imports only `face_presence.dart` (no direct ML Kit import),
- replaces its direct `_faceDetector` usage in `_onFrame`/`_engage` with the `FacePresence`
  instance, whose `onFacePresent` callback triggers the **existing** `_engage()` unchanged.

Net effect: `_engage()`, `faceLogin`, session handling, voice flow — **all unchanged**. Only *how
presence is detected* is swapped per platform.

---

## 5. Web face-presence strategy (pick one)

The web implementation of `FacePresence` needs to decide "a face is present → engage." Three
options, in order of recommendation:

### Option B — reuse the face server as the detector *(recommended)*
Periodically (every ~1–1.5 s) capture a frame and attempt login directly:
- capture still → base64 → `POST /api/auth/face` (`backend.faceLogin`).
- `200` → recognised worker → proceed (this *is* the engage result).
- `400`/`422`-origin (no single clear face) or `401` (no match) → wait the cooldown, retry.

**Why recommended:** no browser ML, no new dependency, reuses the exact backend path Android uses.
The face server already does face detection (returns `422` for no/multiple faces), so it doubles as
the presence detector. Mirrors the existing `_fallbackTick()` design. Cost: one small HTTP request
per tick (fine on a LAN kiosk). Add a visible "Looking for your face…" state so it's not silent.

### Option A — in-browser detection (MediaPipe / TF.js BlazeFace)
Run a JS face detector on the video stream via JS interop; only call `faceLogin` once a face is
seen. Closest to Android's local-trigger behavior; truly hands-free with no polling. Cost: JS
interop + bundling a web ML model; most integration work.

### Option C — tap-to-scan
Show a "Tap to scan your face" button; on tap, capture + `faceLogin`. Simplest; **loses hands-free**.
Acceptable only as a fallback/demo.

> Decision needed before implementing: default to **Option B** unless hands-free-without-polling is
> required, in which case **Option A**.

---

## 6. Browser-policy handling

### 6.1 Serve over HTTPS (secure context)
Camera + mic require HTTPS (or `localhost`). For a LAN kiosk:
- serve the built web app over TLS (reverse proxy / self-signed cert trusted on the kiosk device),
  **or** run the browser pointed at `https://…`.
- Document this in the README web section. No app-code change, but **mandatory** or capture fails.

### 6.2 Audio unlock (autoplay policy)
Add a web-only **start gate**: a full-screen "Tap to start" shown once on load (behind `kIsWeb`).
The tap:
- plays/primes an (empty) audio element to satisfy the autoplay gesture requirement, then
- begins the normal hands-free loop.
After this one gesture, Sarvam TTS playback works for the rest of the session. On Android this gate
is **not** shown (`kIsWeb` guard) — no behavior change.

---

## 7. Device fallbacks on web

The device STT/TTS fallbacks are weak/absent on web; the web build should rely on the **Sarvam**
paths (which need the key) and skip device fallbacks:
- `speech_to_text` / `flutter_tts` fallbacks → guard out on web (`kIsWeb`). Partial precedent already
  exists in [`lib/services/voice_service.dart`](aawaaz-mobile/lib/services/voice_service.dart) (e.g.
  the `kIsWeb` speech-rate branch ~line 65).
- Streaming STT (`/ws/stt`) and Sarvam TTS are the primary web paths and already work.

Implication: a **Sarvam API key must be configured on the backend** for the web kiosk to be fully
functional (no device fallback to lean on). Note this in the README.

---

## 8. File-by-file change list

| File | Change |
|---|---|
| `lib/kiosk/face_presence/face_presence.dart` | **New.** Interface + conditional `export`. |
| `lib/kiosk/face_presence/face_presence_mobile.dart` | **New.** Move the current ML Kit code here verbatim (detector create/close, `processImage`, `_toInputImage`), exposed via `FacePresence`. |
| `lib/kiosk/face_presence/face_presence_web.dart` | **New.** Web presence per §5 (Option B default). |
| `lib/kiosk/face_presence/face_presence_stub.dart` | **New.** Throws `UnsupportedError`; satisfies compile. |
| `lib/screens/kiosk_screen.dart` | Remove direct `google_mlkit_face_detection` import; use `FacePresence`. `_onFrame` logic moves into the mobile impl; `onFacePresent` → existing `_engage()` (unchanged). Keep `_fallbackTick` semantics. |
| `lib/main.dart` or kiosk entry | Web-only "Tap to start" audio-unlock gate (`kIsWeb`). |
| `lib/services/voice_service.dart` | Ensure device STT/TTS fallbacks are skipped on web (`kIsWeb`). |
| `web/index.html` | Ensure camera/mic permissions prompt works; any needed meta for secure context. |
| `pubspec.yaml` | If Option A: add the web detector dependency. If Option B/C: **no new dependency**. |
| `README.md` | New "Run the kiosk in a browser" subsection: HTTPS requirement, Sarvam key requirement, Chrome kiosk-mode note; update the "Web build — limited preview" line. |

No backend / face-server / `aawaaz-face` changes.

---

## 9. Testing & acceptance

**Must stay green (Android untouched):**
- `cd aawaaz-mobile && flutter analyze && flutter test`.
- Manual Android device run: face login greets by name, speak a request → confirm → ticket, and
  check-status — all identical to pre-change.

**New (web):**
- `flutter build web` succeeds **with ML Kit not referenced in the web bundle**.
- Served over HTTPS: camera + mic permission prompts appear; "Tap to start" unlocks audio.
- End-to-end in Chrome: face login (per §5) → greeting (Sarvam TTS plays) → spoken request via
  `/ws/stt` → confirm → ticket created.
- Graceful states: no-face / not-recognised shows the right prompt and keeps scanning.

**Acceptance criteria:**
1. Android behavior and tests unchanged.
2. Web build compiles without ML Kit.
3. Full face+voice+ticket flow works in a browser over HTTPS with a Sarvam key set.
4. All platform differences live behind conditional imports or `kIsWeb` — no ML Kit on web, no
   web-only UI on Android.

---

## 10. Risks & isolation

- **Shared-file risk:** the only Android-used file edited is `kiosk_screen.dart` (swap detector for
  `FacePresence`). Keep the ML Kit code *moved, not rewritten*; re-run Android tests + a device pass.
- **Polling cost (Option B):** one capture+request per ~1.5 s during scanning; negligible on LAN,
  and only while idle at the home screen.
- **HTTPS friction:** certs on the kiosk device; a one-time setup, documented in the README.
- **No Sarvam key on web = degraded:** without the key there's no device fallback on web, so voice
  won't work — call this out in the README.

---

## 11. Build order

1. Introduce the `FacePresence` abstraction; move ML Kit into `_mobile`; wire `kiosk_screen.dart` to
   it. Verify **Android unchanged** (analyze/test/device).
2. Implement `face_presence_web.dart` (Option B). Add the web "Tap to start" audio-unlock gate.
3. Guard device STT/TTS fallbacks on web; confirm `/ws/stt` + Sarvam TTS paths.
4. HTTPS serving + README web section.
5. `flutter build web`; full browser E2E; final Android regression pass.
