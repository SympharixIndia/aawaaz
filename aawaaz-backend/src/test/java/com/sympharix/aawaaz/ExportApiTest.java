package com.sympharix.aawaaz;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

import java.time.LocalDate;
import java.time.ZoneId;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.transaction.annotation.Transactional;

import com.jayway.jsonpath.JsonPath;

@SpringBootTest
@AutoConfigureMockMvc
@Transactional
class ExportApiTest {

    @Autowired
    private MockMvc mvc;

    private static final String IST_DATE =
            LocalDate.now(ZoneId.of("Asia/Kolkata")).toString();

    private int registerWorker() throws Exception {
        String resp = mvc.perform(post("/api/workers")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {"username":"ravi","name":"Ravi","password":"1234",
                                 "profession":"operator","languageCode":"hi-IN",
                                 "phoneCountryCode":"+91","phoneNumber":"9876543210"}"""))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return JsonPath.read(resp, "$.id");
    }

    private void createRequest(int workerId) throws Exception {
        mvc.perform(post("/api/requests")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {"workerId":%d,"originalText":"mujhe chutti chahiye",
                                 "originalLanguage":"hi-IN","categoryKey":"leave","urgency":"NORMAL"}"""
                                .formatted(workerId)))
                .andExpect(status().isCreated());
    }

    @Test
    void rangeRequiresBothDates() throws Exception {
        mvc.perform(get("/api/requests").param("from", IST_DATE))
                .andExpect(status().isBadRequest());
    }

    @Test
    void rangeRejectsFromAfterTo() throws Exception {
        mvc.perform(get("/api/requests")
                        .param("from", "2026-12-09").param("to", "2026-12-08"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void rangeReturnsRequestsInWindow() throws Exception {
        int id = registerWorker();
        createRequest(id);
        mvc.perform(get("/api/requests").param("from", IST_DATE).param("to", IST_DATE))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].categoryKey").value("leave"));
    }

    @Test
    void exportReturnsAnXlsxFile() throws Exception {
        int id = registerWorker();
        createRequest(id);
        byte[] body = mvc.perform(get("/api/export/requests.xlsx")
                        .param("from", IST_DATE).param("to", IST_DATE))
                .andExpect(status().isOk())
                .andExpect(result -> {
                    String ct = result.getResponse().getContentType();
                    assertTrue(ct != null && ct.contains("spreadsheetml"),
                            "content-type should be xlsx, was " + ct);
                })
                .andReturn().getResponse().getContentAsByteArray();
        assertTrue(body.length > 0, "export body should be non-empty");
        // .xlsx is a ZIP: first two bytes are 'P','K'.
        assertEquals('P', body[0]);
        assertEquals('K', body[1]);
    }

    @Test
    void exportWithoutDatesStillWorks() throws Exception {
        mvc.perform(get("/api/export/requests.xlsx"))
                .andExpect(status().isOk());
    }
}
