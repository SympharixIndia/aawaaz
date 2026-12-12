package com.sympharix.aawaaz;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.util.Optional;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

import com.sympharix.aawaaz.domain.User;
import com.sympharix.aawaaz.service.PhoneService;

/**
 * The inbound caller number may arrive as +91…, 0…, or a bare 10-digit number (with or without
 * spaces/dashes) — all three must resolve to the same registered worker.
 */
@SpringBootTest
@AutoConfigureMockMvc
@Transactional
class PhoneIdentifyTest {

    @Autowired
    private MockMvc mvc;

    @Autowired
    private PhoneService phone;

    @BeforeEach
    void registerWorker() throws Exception {
        mvc.perform(post("/api/workers")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {"username":"ravi","name":"Ravi","password":"1234",
                                 "profession":"operator","languageCode":"hi-IN",
                                 "phoneCountryCode":"+91","phoneNumber":"7003598989"}"""))
                .andExpect(status().isCreated());
    }

    @Test
    void matchesAllThreeCallerFormats() {
        for (String caller : new String[] {
                "+917003598989", // +91 appended
                "07003598989",   // 0 trunk prefix
                "7003598989",    // bare 10-digit
                "+91 700 3598989", // spaces
                "0-700-3598989",   // dashes + trunk prefix
        }) {
            Optional<User> w = phone.identify(caller);
            assertTrue(w.isPresent(), "should match caller: " + caller);
            assertEquals("Ravi", w.get().getName());
        }
    }

    @Test
    void identifyReturnsCallerInPlus91Form() throws Exception {
        // Caller arrives with a trunk prefix; the response normalises it to +91XXXXXXXXXX.
        mvc.perform(post("/api/phone/identify")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"caller\":\"07003598989\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.recognized").value(true))
                .andExpect(jsonPath("$.name").value("Ravi"))
                .andExpect(jsonPath("$.caller").value("+917003598989"));
    }

    @Test
    void doesNotMatchAnotherNumber() {
        assertTrue(phone.identify("+919999999999").isEmpty());
        assertTrue(phone.identify("9999999999").isEmpty());
    }

    @Test
    void doesNotMatchOnAPartialTail() {
        // A too-short fragment must not match on the number's tail.
        assertTrue(phone.identify("3598989").isEmpty());
    }

    // --- POST /api/phone/requests shares the same caller lookup -------------------------------

    @Test
    void createsTicketForAnyCallerFormat() throws Exception {
        for (String caller : new String[] {
                "+917003598989", "07003598989", "7003598989",
        }) {
            mvc.perform(post("/api/phone/requests")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{\"caller\":\"" + caller + "\","
                                    + "\"text\":\"I need leave tomorrow\",\"language\":\"hi-IN\"}"))
                    .andExpect(status().isOk())
                    .andExpect(jsonPath("$.ticketNo").isNumber());
        }
    }

    @Test
    void unregisteredCallerCannotCreateTicket() throws Exception {
        mvc.perform(post("/api/phone/requests")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"caller\":\"9999999999\","
                                + "\"text\":\"I need leave\",\"language\":\"hi-IN\"}"))
                .andExpect(status().isNotFound());
    }
}
