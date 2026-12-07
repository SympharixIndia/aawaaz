package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.Pattern;

/**
 * Partial update of a worker — every field is optional; only non-null fields are changed.
 * Patterns validate only when a value is present (bean validation skips nulls). Blank
 * {@code password} / {@code photoBase64} mean "keep the existing PIN / face".
 */
public record WorkerUpdateRequest(
        String name,
        String profession,
        String languageCode,
        @Pattern(regexp = "\\+\\d{1,3}", message = "country code like +91")
        String phoneCountryCode,
        @Pattern(regexp = "\\d{10}", message = "10-digit phone number")
        String phoneNumber,
        String username,
        String password,
        String photoBase64) {
}
