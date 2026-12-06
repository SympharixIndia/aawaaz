package com.sympharix.aawaaz.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;

import com.sympharix.aawaaz.web.dto.IntentResponse;

/**
 * Parsing of the LLM's JSON reply (V6-2), exercised directly so no network/key is needed.
 * The live LLM call falls back to the rule classifier (covered by IntentApiTest).
 */
@SpringBootTest
class IntentServiceTest {

    @Autowired
    private IntentService intent;

    @Test
    void parsesCheckStatusWithTicketNumber() {
        IntentResponse r = intent.fromLlmContent(
                "{\"intent\":\"CHECK_STATUS\",\"ticketNumber\":42,\"requestText\":null}", "orig");
        assertEquals(IntentResponse.CHECK_STATUS, r.intent());
        assertEquals(42, r.ticketNumber());
        assertNull(r.requestText());
    }

    @Test
    void parsesRaiseRequestInsideMarkdownFence() {
        IntentResponse r = intent.fromLlmContent(
                "```json\n{\"intent\":\"RAISE_REQUEST\",\"ticketNumber\":null,"
                        + "\"requestText\":\"needs leave tomorrow\"}\n```",
                "I need leave tomorrow");
        assertEquals(IntentResponse.RAISE_REQUEST, r.intent());
        assertEquals("needs leave tomorrow", r.requestText());
        assertNull(r.ticketNumber());
    }

    @Test
    void raiseRequestFallsBackToOriginalWhenModelGivesNoText() {
        IntentResponse r = intent.fromLlmContent(
                "{\"intent\":\"RAISE_REQUEST\"}", "my original problem");
        assertEquals(IntentResponse.RAISE_REQUEST, r.intent());
        assertEquals("my original problem", r.requestText());
    }

    @Test
    void parsesCategoryFromLlm() {
        IntentResponse r = intent.fromLlmContent(
            "{\"intent\":\"RAISE_REQUEST\",\"requestText\":\"needs salary advance\","
                + "\"category\":\"advance\"}",
            "orig");
        assertEquals(IntentResponse.RAISE_REQUEST, r.intent());
        assertEquals("advance", r.category());
    }

    @Test
    void invalidCategoryBecomesNull() {
        IntentResponse r = intent.fromLlmContent(
            "{\"intent\":\"RAISE_REQUEST\",\"requestText\":\"x\",\"category\":\"money\"}",
            "orig");
        assertEquals(IntentResponse.RAISE_REQUEST, r.intent());
        assertNull(r.category());
    }

    @Test
    void unparseableContentReturnsNull() {
        assertNull(intent.fromLlmContent("sorry, I cannot help with that", "x"));
    }

    @Test
    void ticketNumberAsStringIsParsed() {
        IntentResponse r = intent.fromLlmContent(
                "{\"intent\":\"CHECK_STATUS\",\"ticketNumber\":\"42\"}", "orig");
        assertEquals(IntentResponse.CHECK_STATUS, r.intent());
        assertEquals(42, r.ticketNumber());
    }
}
