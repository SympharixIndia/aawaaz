package com.sympharix.aawaaz.web;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import com.sympharix.aawaaz.service.PhoneService;
import com.sympharix.aawaaz.web.dto.PhoneIdentifyRequest;
import com.sympharix.aawaaz.web.dto.PhoneIdentifyResponse;
import com.sympharix.aawaaz.web.dto.PhoneTicketRequest;
import com.sympharix.aawaaz.web.dto.PhoneTicketResponse;

import jakarta.validation.Valid;

/**
 * Inbound phone line for ticket creation (see {@code PHONE_INBOUND_PLAN.md}). Called by the Sarvam
 * voice agent's HTTPS tools during a call:
 *
 * <ul>
 *   <li>{@code POST /api/phone/identify} — {@code on_start}: recognise the worker by caller number.</li>
 *   <li>{@code POST /api/phone/requests} — {@code run}: file the ticket after the worker confirms,
 *       return the ticket number to read back.</li>
 * </ul>
 *
 * <p>Secured by a shared bearer token (env {@code PHONE_INBOUND_TOKEN}) the agent sends as
 * {@code Authorization: Bearer <token>}. When the token is blank the feature is <b>off</b> and both
 * endpoints return 503 — so local runs and tests never expose the line (same discipline as the
 * outbound {@code CallService}).
 */
@RestController
@RequestMapping("/api/phone")
public class PhoneController {

    private final PhoneService phone;
    private final String token;

    public PhoneController(
            PhoneService phone,
            @Value("${phone.inbound-token:}") String token) {
        this.phone = phone;
        this.token = token;
    }

    @PostMapping("/identify")
    public PhoneIdentifyResponse identify(
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String auth,
            @Valid @RequestBody PhoneIdentifyRequest req) {
        authorize(auth);
        return phone.identify(req.caller())
                .map(w -> new PhoneIdentifyResponse(true, w.getId(), w.getName(), w.getLanguageCode()))
                .orElseGet(() -> new PhoneIdentifyResponse(false, null, null, null));
    }

    @PostMapping("/requests")
    public PhoneTicketResponse createRequest(
            @RequestHeader(value = HttpHeaders.AUTHORIZATION, required = false) String auth,
            @Valid @RequestBody PhoneTicketRequest req) {
        authorize(auth);
        return phone.createTicket(req.caller(), req.text(), req.language());
    }

    /** Blank token → feature off (503). Token set → require an exact {@code Bearer} match (else 401). */
    private void authorize(String authHeader) {
        if (token.isBlank()) {
            throw new ResponseStatusException(
                    HttpStatus.SERVICE_UNAVAILABLE, "Phone inbound not configured");
        }
        if (!("Bearer " + token).equals(authHeader)) {
            throw new ResponseStatusException(
                    HttpStatus.UNAUTHORIZED, "Invalid or missing bearer token");
        }
    }
}
