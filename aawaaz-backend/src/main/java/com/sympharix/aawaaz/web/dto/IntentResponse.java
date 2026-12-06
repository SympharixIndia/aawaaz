package com.sympharix.aawaaz.web.dto;

/**
 * The classified intent of a worker utterance.
 *
 * <ul>
 *   <li>{@code RAISE_REQUEST} — file a new request; {@code requestText} carries the problem.</li>
 *   <li>{@code CHECK_STATUS} — look up a request; {@code ticketNumber} is set when it could be
 *       extracted (otherwise the kiosk asks for it by voice).</li>
 *   <li>{@code UNKNOWN} — could not be classified; the kiosk re-prompts once.</li>
 * </ul>
 */
public record IntentResponse(
        String intent, Integer ticketNumber, String requestText, String category) {

    public static final String RAISE_REQUEST = "RAISE_REQUEST";
    public static final String CHECK_STATUS = "CHECK_STATUS";
    public static final String UNKNOWN = "UNKNOWN";

    public static IntentResponse raiseRequest(String requestText) {
        return new IntentResponse(RAISE_REQUEST, null, requestText, null);
    }

    public static IntentResponse raiseRequest(String requestText, String category) {
        return new IntentResponse(RAISE_REQUEST, null, requestText, category);
    }

    public static IntentResponse checkStatus(Integer ticketNumber) {
        return new IntentResponse(CHECK_STATUS, ticketNumber, null, null);
    }

    public static IntentResponse unknown() {
        return new IntentResponse(UNKNOWN, null, null, null);
    }
}
