# Inbound Phone Line for Ticket Creation — Plan

> Status: **planning only — no code in this PR.** Development lands in a later phase.

## 1. Goal

Let a worker who is **not at the workplace** raise a request by phone. The worker calls a
**dedicated PSTN number from their registered phone**, is **identified by their caller number**
(instead of by face), **speaks their request** in their own language, confirms it, and a **ticket
is created** in the existing backend — the same ticket a kiosk request produces, visible on the
same manager dashboard.

This closes the last gap in coverage: today a worker must be physically present at the kiosk
(face + voice). The phone line serves absentees, remote shifts, and anyone off the floor.

## 2. Scope & the telephony split

| Direction | Purpose | Telephony | Status |
|---|---|---|---|
| **Outbound** | Manager-decision callback ("press 1 to hear the decision") | **Our own self-hosted dialer** (`CALL_SERVICE_URL`, `POST /v1/calls`) | Already built — see [`CALL_NOTIFICATION_PLAN.md`](CALL_NOTIFICATION_PLAN.md). **No change.** |
| **Inbound** | Worker calls in to raise a ticket | **Sarvam Voice Agents** (Sarvam telephony) | This plan. |

Decision confirmed: inbound uses **Sarvam's telephony**, not the self-hosted dialer. The
self-hosted dialer stays outbound-only.

## 3. Why Sarvam Voice Agents fit

Sarvam Voice Agents provide a managed inbound pipeline
(`PSTN/SIP → STT → LLM → TTS → caller`) plus hooks that let the agent talk to **our** backend
mid-call, so the agent can identify the worker and create the real ticket in our Spring backend.

Confirmed from Sarvam docs:

1. **Rent a number from Sarvam** (Deploy → Phone Numbers → Add Connection → Rent from Sarvam).
   Indian numbers exist in the catalog; **KYC is mandatory**, minimum 30-day rental, billed from
   the Sarvam wallet. Alternative: *bring your own* telephony (Twilio / Exotel / Vobiz / Teler).
2. **Inbound deployment** links the number to the agent; any call is answered by the agent.
3. **Caller phone number (ANI)** is available to the agent — this replaces face auth.
4. **HTTPS API tool** — the agent calls our HTTP endpoints at three timings:
   - `on_start` — fires at call start → identify the worker from the caller number.
   - `run` — LLM-callable mid-conversation → create the ticket and return the ticket number to
     read back to the caller.
   - `on_end` — fires at call end.
5. **Post-call webhook** — after the call, Sarvam POSTs `{ transcript, duration, caller number,
   agent variables }` to our server for audit.
6. **Language** — agents support a starting language, allowed languages, and **mid-call
   switching**, so we pass the worker's language (from identify) and the agent speaks
   Hindi / Bengali / English accordingly.

Docs: Deploy overview, Inbounds, Rent-from-Sarvam, HTTPS API tool, Voice Agents quickstart
(`docs.sarvam.ai/voice-agents/...`).

## 4. Interaction model — conversational, not DTMF

Sarvam Voice Agents are **conversational**, not classic DTMF keypad IVR (keypresses are not the
voice-agent paradigm). The original "press 1 to register / press a number to confirm" idea maps to
voice turns, which is cleaner and matches the kiosk's voice-first UX:

- "press 1 to register a query" → the agent simply asks: *"Namaste Ramesh, aap kya madad chahte
  hain?"*
- "press a number to confirm" → the agent **reads the request back and asks for a spoken
  confirmation**: *"Aapko kal chhutti chahiye, sahi hai? Haan boliye."* before creating the ticket.

**Open decision:** if physical keypresses (DTMF) are a hard requirement, that points to a
*bring-your-own-telephony* IVR (the existing dialer could be extended for inbound) rather than
Sarvam Voice Agents. Default assumption for this plan: **conversational confirm.**

## 5. End-to-end flow

```
Worker dials the Sarvam number (from their registered phone)
   │
   ▼
Sarvam inbound deployment → AI agent answers
   │
1 on_start tool ─▶ POST /api/phone/identify { caller: "+9170..." }
                   └─ backend matches a registered worker by phone
                   └─ returns { recognized, name, languageCode, workerId } as agent variables
   │
2 Agent greets by name, switches to the worker's language.
   (unknown number → polite "not recognised"; see §8)
   │
3 Worker speaks the request (leave / advance / safety …) — Sarvam STT + LLM
   │
4 Agent reads it back and asks for a spoken yes/no (voice confirm)
   │
5 run tool (on "yes") ─▶ POST /api/phone/requests { caller, text, language }
                         └─ classify category + urgency (reuse IntentService)
                         └─ translate text → English (reuse existing translation)
                         └─ RequestService.create(...)
                         └─ returns { ticketNo, categoryLabel }
   │
6 Agent speaks the ticket number → ends the call
   │
7 Post-call webhook ─▶ POST /api/phone/webhook { transcript, caller, duration }
                       └─ store audit trail
```

## 6. Backend work (later phase — not in this PR)

Most primitives already exist and are reused: `IntentService` (category + urgency), translation to
English, `RequestService.create`, categories. Net-new work:

1. **Worker lookup by phone** — ⚠️ a real gap today: `UserRepository` has **no `findByPhone`**.
   Add one, normalizing to E.164 (`phoneCountryCode + phoneNumber`, e.g. `+917003598989`).
2. **New `PhoneController`** (3 endpoints), secured by a **shared bearer token** the Sarvam tool
   sends — mirror the existing `CALL_SERVICE_TOKEN` env pattern → `PHONE_INBOUND_TOKEN`:
   - `POST /api/phone/identify` → `{ recognized, workerId, name, languageCode }`
   - `POST /api/phone/requests` → identify → classify → translate → create →
     `{ ticketNo, categoryLabel }`.
     Orchestrates the existing `CreateRequestRequest` fields
     (`workerId, originalText, originalLanguage, categoryKey, urgency`).
   - `POST /api/phone/webhook` → persist transcript / audit (+ optional dedup).
3. **Config block + feature gate** — blank token → endpoints reject / feature off, so local runs
   and tests never expose the line (same discipline as `CallService`).
4. **Channel marker** on the request (e.g. `channel = PHONE`, raw transcript) so phone tickets are
   distinguishable from kiosk tickets on the dashboard.

The Sarvam side is **config, not code**: create the agent (system prompt + allowed languages
hi/bn/en), add the two API tools pointing at our endpoints with the bearer header, rent + attach
the number via an inbound deployment, set the post-call `webhook_config`.

## 7. Reuse map (what already exists)

| Needed | Status |
|---|---|
| Classify utterance → category + urgency | ✅ `IntentService` / `POST /api/intent` |
| Translate request text → English | ✅ existing translation path in `RequestService` |
| Create a ticket | ✅ `RequestService.create` / `POST /api/requests` (`CreateRequestRequest`) |
| Worker phone + language on file | ✅ `users` (V8): `phone_country_code`, `phone_number`, `language_code` |
| Env-gated external-service pattern | ✅ `CallService` (`CALL_SERVICE_*`), `TtsService` |
| **Find a worker by phone** | ❌ **missing — add `UserRepository.findByPhone…`** |
| Public HTTPS entry for Sarvam tools/webhook | ❌ today the backend is LAN HTTP — see §8 |

## 8. Risks & considerations

- **Caller-ID spoofing** — identifying purely by ANI means a spoofed registered number could file a
  ticket. Acceptable for a hackathon; for production add a spoken 4-digit PIN or SMS OTP step.
- **Only registered numbers** can file tickets — need a clear "number not recognised" path
  (see open decision §9).
- **KYC + 30-day rental + per-minute voice-agent cost** (Sarvam wallet) — real onboarding + cost;
  the dedicated number may not be live immediately. **Demo fallback:** test the agent in the Sarvam
  dashboard / via an outbound test call before a number is provisioned.
- **Public reachability** — the Sarvam API tools and post-call webhook need the backend on a
  **public HTTPS URL** (EC2 + TLS, or an ngrok tunnel for a demo). Today the app reaches the
  backend over LAN HTTP.
- **Create mid-call (`run`) vs post-call webhook** — use the **`run` tool** so the agent can read
  the ticket number back to the caller; keep the webhook for **audit only**. A webhook-only design
  cannot speak the ticket number to the worker.
- **Call drop before confirm** → no ticket (confirmation gates creation, avoiding accidental
  tickets).

## 9. Open decisions (resolve before development)

1. **DTMF keypresses vs conversational confirm** — default: conversational ("say yes"). Keypad →
   bring-your-own IVR, off Sarvam Voice Agents.
2. **Rent the number from Sarvam vs bring your own telephony** — rent = simplest, but KYC + 30-day
   minimum.
3. **Unknown / unregistered caller** — politely reject, or capture a request for a manager to link
   to a worker later?
4. **Identity hardening** — ANI-only (hackathon) or add a spoken PIN / SMS OTP (safer)?

## 10. Out of scope (for now)

- Any code changes (this PR is the plan only).
- Changing the outbound dialer (stays as-is).
- Retrying failed webhooks / a call-delivery dashboard.
- Multi-number routing or per-site numbers.
