package com.sympharix.aawaaz.web.dto;

import com.sympharix.aawaaz.domain.RequestStatus;

/**
 * Parsed disposition: the message for the worker and the status the manager indicated.
 * {@code status} is null when none was spoken (→ the sheet keeps the current status).
 */
public record DispositionResponse(
        RequestStatus status,
        String comment) {
}
