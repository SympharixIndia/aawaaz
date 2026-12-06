package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;

public record WorkerRegistrationRequest(
        @NotBlank String username,
        @NotBlank String name,
        @NotBlank String password,
        String profession,
        @NotBlank String languageCode,
        @NotBlank @Pattern(regexp = "\\+\\d{1,3}", message = "country code like +91")
        String phoneCountryCode,
        @NotBlank @Pattern(regexp = "\\d{10}", message = "10-digit phone number")
        String phoneNumber,
        String photoBase64) {
}
