package com.sympharix.aawaaz.web.dto;

import java.time.Instant;

import com.sympharix.aawaaz.domain.Request;
import com.sympharix.aawaaz.domain.RequestStatus;
import com.sympharix.aawaaz.domain.Urgency;
import com.sympharix.aawaaz.domain.User;

/** Public view of a request — carries both the verbatim and manager-language text. */
public record RequestResponse(
        Long id,
        Long workerId,
        String workerName,
        String workerEmployeeId,
        String workerPhoneCountryCode,
        String workerPhoneNumber,
        String originalText,
        String originalLanguage,
        String translatedText,
        String translatedLanguage,
        String categoryKey,
        Urgency urgency,
        RequestStatus status,
        String managerComment,
        String managerCommentLanguage,
        String managerCommentTranslated,
        String managerCommentTranslatedLanguage,
        Instant commentedAt,
        Instant createdAt,
        Instant updatedAt,
        Instant notifiedAt) {

    /** {@code worker} may be null if the worker row is missing. */
    public static RequestResponse from(Request r, User worker) {
        return new RequestResponse(
                r.getId(), r.getWorkerId(),
                worker == null ? null : worker.getName(),
                worker == null ? null : worker.getEmployeeId(),
                worker == null ? null : worker.getPhoneCountryCode(),
                worker == null ? null : worker.getPhoneNumber(),
                r.getOriginalText(), r.getOriginalLanguage(),
                r.getTranslatedText(), r.getTranslatedLanguage(),
                r.getCategoryKey(), r.getUrgency(), r.getStatus(),
                r.getManagerComment(), r.getManagerCommentLanguage(),
                r.getManagerCommentTranslated(), r.getManagerCommentTranslatedLanguage(),
                r.getCommentedAt(), r.getCreatedAt(), r.getUpdatedAt(), r.getNotifiedAt());
    }
}
