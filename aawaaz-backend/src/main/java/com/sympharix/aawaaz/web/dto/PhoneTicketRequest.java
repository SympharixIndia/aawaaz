package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.NotBlank;

/**
 * Body for {@code POST /api/phone/requests} — the agent's {@code run} tool sends this once the
 * worker has stated and confirmed their request by voice. The backend identifies the worker by
 * {@code caller}, classifies + translates {@code text}, and files the ticket.
 *
 * @param caller   the caller's number (ANI), matched by digits to a registered worker
 * @param text     what the worker said, in their own language
 * @param language the worker's language code (e.g. {@code hi-IN}); optional — falls back to the
 *                 worker's language on file when blank
 */
public record PhoneTicketRequest(
        @NotBlank String caller, @NotBlank String text, String language) {
}
