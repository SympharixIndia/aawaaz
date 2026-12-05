package com.sympharix.aawaaz.web.dto;

/** A single conversation event from the app, for live debugging in the server log. */
public record DebugEventRequest(String role, String message) {
}
