package com.sympharix.aawaaz.web;

import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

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
 */
@RestController
@RequestMapping("/api/phone")
public class PhoneController {

    private final PhoneService phone;

    public PhoneController(PhoneService phone) {
        this.phone = phone;
    }

    @PostMapping("/identify")
    public PhoneIdentifyResponse identify(@Valid @RequestBody PhoneIdentifyRequest req) {
        return phone.identify(req.caller())
                .map(w -> new PhoneIdentifyResponse(true, w.getId(), w.getName(),
                        w.getLanguageCode(), PhoneService.callerNumber(w)))
                .orElseGet(() -> new PhoneIdentifyResponse(false, null, null, null, null));
    }

    @PostMapping("/requests")
    public PhoneTicketResponse createRequest(@Valid @RequestBody PhoneTicketRequest req) {
        return phone.createTicket(req.caller(), req.text(), req.language());
    }
}
