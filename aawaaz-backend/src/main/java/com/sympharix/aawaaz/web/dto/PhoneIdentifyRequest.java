package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * Body for {@code POST /api/phone/identify} — the inbound Sarvam voice agent's {@code on_start}
 * tool sends the caller's phone number (ANI) so the backend can recognise the worker.
 *
 * @param caller the caller's number, ideally E.164 (e.g. {@code +917003598989}); matched by digits.
 */
public record PhoneIdentifyRequest(@NotBlank String caller) {
}
