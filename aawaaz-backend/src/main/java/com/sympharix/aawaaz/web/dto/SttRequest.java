package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.NotBlank;

/** A recorded utterance (base64 WAV) to transcribe, with its expected language. */
public record SttRequest(
        @NotBlank String audioBase64,
        String languageCode) {
}
