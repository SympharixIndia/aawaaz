package com.sympharix.aawaaz.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.mockito.Mockito.lenient;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

import java.util.Map;
import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import com.sympharix.aawaaz.domain.CallTemplate;
import com.sympharix.aawaaz.domain.User;
import com.sympharix.aawaaz.repository.CallTemplateRepository;
import com.sympharix.aawaaz.repository.RequestRepository;

/** Pure unit tests for the decision-call payload/guards (no network, no Spring). */
class CallServiceTest {

    private CallTemplateRepository templates;
    private RequestRepository requests;
    private User worker;

    private CallTemplate template(String intro) {
        CallTemplate t = mock(CallTemplate.class);
        lenient().when(t.getIntroText()).thenReturn(intro);
        return t;
    }

    @BeforeEach
    void setUp() {
        templates = mock(CallTemplateRepository.class);
        requests = mock(RequestRepository.class);
        worker = mock(User.class);
        lenient().when(worker.getId()).thenReturn(5L);
        lenient().when(worker.getLanguageCode()).thenReturn("hi-IN");
        lenient().when(worker.getPhoneCountryCode()).thenReturn("+91");
        lenient().when(worker.getPhoneNumber()).thenReturn("7003598989");
    }

    private CallService service(String baseUrl) {
        return new CallService(baseUrl, "/v1/calls", "", 10, templates, requests);
    }

    @Test
    void notConfiguredWhenUrlBlank() {
        assertFalse(service("").isConfigured());
    }

    @Test
    void toNumberConcatenatesCountryCodeAndNumber() {
        assertEquals("+917003598989", service("").toNumber(worker));
    }

    @Test
    void toNumberIsNullWhenPhoneMissing() {
        when(worker.getPhoneNumber()).thenReturn(null);
        assertNull(service("").toNumber(worker));
    }

    @Test
    void introSubstitutesTicketForTheWorkersLanguage() {
        CallTemplate hi = template("Request {ticket} decided. Press 1.");
        when(templates.findById("hi-IN")).thenReturn(Optional.of(hi));
        assertEquals("Request 7 decided. Press 1.", service("").introFor("hi-IN", 7L));
    }

    @Test
    void introFallsBackToEnglishWhenLanguageHasNoTemplate() {
        CallTemplate en = template("English {ticket}.");
        when(templates.findById("ta-IN")).thenReturn(Optional.empty());
        when(templates.findById("en-IN")).thenReturn(Optional.of(en));
        assertEquals("English 3.", service("").introFor("ta-IN", 3L));
    }

    @Test
    void introUsesBuiltInFallbackWhenNoTemplatesExist() {
        when(templates.findById(org.mockito.ArgumentMatchers.anyString()))
                .thenReturn(Optional.empty());
        assertEquals(
                "The supervisor has made a decision on your request number 9. "
                        + "Press 1 to hear the decision.",
                service("").introFor("en-IN", 9L));
    }

    @Test
    void buildBodyHasTheExactDialerKeys() {
        CallTemplate hi = template("Req {ticket}");
        when(templates.findById("hi-IN")).thenReturn(Optional.of(hi));
        Map<String, Object> body = service("").buildBody(worker, 7L, "Approved");
        assertEquals("+917003598989", body.get("to"));
        assertEquals("hi-IN", body.get("language"));
        assertEquals("Req 7", body.get("text"));
        assertEquals("Approved", body.get("decision_text"));
    }

    @Test
    void notifyIsNoOpAndDoesNotStampWhenUnconfigured() {
        service("").notifyDecision(worker, 7L, "Approved");
        verify(requests, never()).markNotified(
                org.mockito.ArgumentMatchers.any(),
                org.mockito.ArgumentMatchers.any(),
                org.mockito.ArgumentMatchers.any());
    }
}
