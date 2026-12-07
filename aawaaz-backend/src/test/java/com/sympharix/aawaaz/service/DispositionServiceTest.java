package com.sympharix.aawaaz.service;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;

import com.sympharix.aawaaz.domain.RequestStatus;
import com.sympharix.aawaaz.web.dto.DispositionResponse;

/**
 * Parsing of the LLM's JSON reply and the keyword fallback, exercised directly (no key/network).
 * The test profile has no Sarvam key, so {@link DispositionService#parse} uses the rule path.
 */
@SpringBootTest
class DispositionServiceTest {

    @Autowired
    private DispositionService disposition;

    @Test
    void fromLlmContentParsesStatusAndComment() {
        DispositionResponse r = disposition.fromLlmContent(
                "{\"status\":\"RESOLVED\",\"comment\":\"Approved, come Monday\"}", "orig");
        assertEquals(RequestStatus.RESOLVED, r.status());
        assertEquals("Approved, come Monday", r.comment());
    }

    @Test
    void fromLlmContentHandlesFenceAndNoneStatus() {
        DispositionResponse r = disposition.fromLlmContent(
                "```json\n{\"status\":\"NONE\",\"comment\":\"We will see\"}\n```", "orig");
        assertNull(r.status()); // NONE → keep current status
        assertEquals("We will see", r.comment());
    }

    @Test
    void keywordRulesDetectStatus() {
        assertEquals(RequestStatus.RESOLVED, disposition.statusByRules("approved, come tomorrow"));
        assertEquals(RequestStatus.RESOLVED, disposition.statusByRules("request is rejected"));
        assertEquals(RequestStatus.IN_PROGRESS,
                disposition.statusByRules("I am looking into it"));
        assertEquals(RequestStatus.OPEN, disposition.statusByRules("keep it open for now"));
        assertNull(disposition.statusByRules("come to my office"));
    }

    @Test
    void parseFallsBackToFullTextWhenNoKey() {
        DispositionResponse r = disposition.parse("approved, see you Monday");
        assertEquals(RequestStatus.RESOLVED, r.status());
        assertEquals("approved, see you Monday", r.comment());
    }
}
