package com.sympharix.aawaaz.web.dto;

import jakarta.validation.constraints.NotBlank;

/** A manager's spoken disposition to parse into {@code {status, comment}}. */
public record DispositionRequest(
        @NotBlank String text,
        String language) {
}
