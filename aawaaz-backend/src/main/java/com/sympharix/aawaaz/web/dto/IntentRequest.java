package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.NotBlank;

/** A recognised worker utterance to classify into an intent. */
public record IntentRequest(
        @NotBlank String text,
        @NotBlank String languageCode) {
}
