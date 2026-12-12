package com.sympharix.aawaaz.web.dto;

/**
 * Result of {@code POST /api/phone/identify}. When {@code recognized} is false the other fields
 * are null and the agent should hand off politely (unregistered caller).
 *
 * <p>{@code caller} is the worker's number in {@code +91XXXXXXXXXX} form (10-digit national number
 * prefixed with {@code +91}) — handy for the voice agent / callback.
 */
public record PhoneIdentifyResponse(
        boolean recognized, Long workerId, String name, String languageCode, String caller) {
}
