package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.NotBlank;

/** Text to synthesise into speech (Sarvam TTS), in the given language. */
public record TtsRequest(
        @NotBlank String text,
        @NotBlank String languageCode) {
}
