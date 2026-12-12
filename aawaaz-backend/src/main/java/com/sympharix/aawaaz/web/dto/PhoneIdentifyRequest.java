package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * Body for {@code POST /api/phone/identify} — the inbound Sarvam voice agent's {@code on_start}
 * tool sends the caller's phone number (ANI) so the backend can recognise the worker.
 *
 * @param caller the caller's number — any of {@code +917003598989}, {@code 07003598989}, or a bare
 *               {@code 7003598989} (spaces/dashes ok); matched on the national 10-digit number.
 */
public record PhoneIdentifyRequest(@NotBlank String caller) {
}
