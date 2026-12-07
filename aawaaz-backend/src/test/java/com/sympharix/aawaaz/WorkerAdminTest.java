package com.sympharix.aawaaz;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.patch;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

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
class WorkerAdminTest {

    @Autowired
    private MockMvc mvc;

    /** Registers a worker and returns the new id. */
    private int register(String username, String phone) throws Exception {
        String body = """
                {"username":"%s","name":"Worker","password":"1234",
                 "profession":"operator","languageCode":"hi-IN",
                 "phoneCountryCode":"+91","phoneNumber":"%s"}""".formatted(username, phone);
        String resp = mvc.perform(post("/api/workers")
                        .contentType(MediaType.APPLICATION_JSON).content(body))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        return JsonPath.read(resp, "$.id");
    }

    private int adminId() throws Exception {
        String resp = mvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"username\":\"admin\",\"password\":\"admin123\"}"))
                .andReturn().getResponse().getContentAsString();
        return JsonPath.read(resp, "$.id");
    }

    @Test
    void listReturnsOnlyWorkers() throws Exception {
        register("ravi", "9876543210");
        mvc.perform(get("/api/workers"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(1))
                .andExpect(jsonPath("$[0].username").value("ravi"))
                .andExpect(jsonPath("$[0].userType").value("WORKER"));
    }

    @Test
    void updateChangesFields() throws Exception {
        int id = register("ravi", "9876543210");
        mvc.perform(patch("/api/workers/" + id)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"Ravi Kumar\",\"phoneNumber\":\"9000000000\"}"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.name").value("Ravi Kumar"))
                .andExpect(jsonPath("$.phoneNumber").value("9000000000"))
                .andExpect(jsonPath("$.username").value("ravi")); // unchanged
    }

    @Test
    void updateToTakenUsernameIsConflict() throws Exception {
        register("ravi", "9876543210");
        int id = register("amit", "9876500000");
        mvc.perform(patch("/api/workers/" + id)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"username\":\"ravi\"}"))
                .andExpect(status().isConflict());
    }

    @Test
    void updateWithBadPhoneIsBadRequest() throws Exception {
        int id = register("ravi", "9876543210");
        mvc.perform(patch("/api/workers/" + id)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"phoneNumber\":\"123\"}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void deactivateHidesFromListAndBlocksLogin() throws Exception {
        int id = register("ravi", "9876543210");
        mvc.perform(delete("/api/workers/" + id)).andExpect(status().isNoContent());

        mvc.perform(get("/api/workers"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.length()").value(0));

        mvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"username\":\"ravi\",\"password\":\"1234\"}"))
                .andExpect(status().isUnauthorized());
    }

    @Test
    void cannotUpdateOrDeactivateAManager() throws Exception {
        int id = adminId();
        mvc.perform(patch("/api/workers/" + id)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"Hacked\"}"))
                .andExpect(status().isBadRequest());
        mvc.perform(delete("/api/workers/" + id)).andExpect(status().isBadRequest());
    }

    @Test
    void updateMissingWorkerIs404() throws Exception {
        mvc.perform(patch("/api/workers/999999")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"name\":\"Nobody\"}"))
                .andExpect(status().isNotFound());
    }
}
