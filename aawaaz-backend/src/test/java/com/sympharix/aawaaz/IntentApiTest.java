package com.sympharix.aawaaz;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.nio.charset.StandardCharsets;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;

/** Rule-based intent classification (V6-1) across English, Hindi, and Bengali. */
@SpringBootTest
@AutoConfigureMockMvc
class IntentApiTest {

    @Autowired
    private MockMvc mvc;

    /** POST /api/intent with a UTF-8 JSON body so non-ASCII scripts survive. */
    private org.springframework.test.web.servlet.ResultActions classify(String text, String lang)
            throws Exception {
        String body = "{\"text\":\"" + text + "\",\"languageCode\":\"" + lang + "\"}";
        return mvc.perform(post("/api/intent")
                .contentType(MediaType.APPLICATION_JSON)
                .content(body.getBytes(StandardCharsets.UTF_8)));
    }

    @Test
    void englishProblemIsRaiseRequest() throws Exception {
        classify("I need leave tomorrow", "en-IN")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.intent").value("RAISE_REQUEST"))
                .andExpect(jsonPath("$.requestText").value("I need leave tomorrow"))
                .andExpect(jsonPath("$.ticketNumber").doesNotExist());
    }

    @Test
    void englishStatusWithNumberIsCheckStatus() throws Exception {
        classify("what is the status of ticket 42", "en-IN")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.intent").value("CHECK_STATUS"))
                .andExpect(jsonPath("$.ticketNumber").value(42));
    }

    @Test
    void bareNumberIsCheckStatus() throws Exception {
        classify("42", "en-IN")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.intent").value("CHECK_STATUS"))
                .andExpect(jsonPath("$.ticketNumber").value(42));
    }

    @Test
    void hindiProblemIsRaiseRequest() throws Exception {
        // "मुझे कल छुट्टी चाहिए" — I need leave tomorrow
        classify("मुझे कल छुट्टी चाहिए", "hi-IN")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.intent").value("RAISE_REQUEST"));
    }

    @Test
    void hindiStatusWithDevanagariNumberIsCheckStatus() throws Exception {
        // "टिकट ४२ की स्थिति" — status of ticket 42 (Devanagari ४२)
        classify("टिकट ४२ की स्थिति", "hi-IN")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.intent").value("CHECK_STATUS"))
                .andExpect(jsonPath("$.ticketNumber").value(42));
    }

    @Test
    void bengaliStatusWithBengaliNumberIsCheckStatus() throws Exception {
        // "আমার টিকিট ৪২ এর অবস্থা" — status of my ticket 42 (Bengali ৪২)
        classify("আমার টিকিট ৪২ এর অবস্থা", "bn-IN")
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.intent").value("CHECK_STATUS"))
                .andExpect(jsonPath("$.ticketNumber").value(42));
    }

    @Test
    void blankTextIsBadRequest() throws Exception {
        classify("   ", "en-IN").andExpect(status().isBadRequest());
    }
}
