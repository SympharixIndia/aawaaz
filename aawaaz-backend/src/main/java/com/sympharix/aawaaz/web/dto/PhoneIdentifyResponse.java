package com.sympharix.aawaaz.web.dto;

/**
 * Result of {@code POST /api/phone/identify}. When {@code recognized} is false the other fields
 * are null and the agent should hand off politely (unregistered caller).
 */
public record PhoneIdentifyResponse(
        boolean recognized, Long workerId, String name, String languageCode) {
}
