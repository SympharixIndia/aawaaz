package com.sympharix.aawaaz.web.dto;

/**
 * Result of {@code POST /api/phone/requests}: the created ticket number the agent reads back to
 * the caller, plus the human-readable category label.
 */
public record PhoneTicketResponse(long ticketNo, String categoryLabel) {
}
