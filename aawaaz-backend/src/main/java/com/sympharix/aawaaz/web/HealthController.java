package com.sympharix.aawaaz.web;

import java.time.Instant;
import java.util.Map;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * Health endpoint. The root path `/` is left to the static web UI
 * (Flutter web build under resources/static), served by Spring Boot.
 */
@RestController
public class HealthController {

    @GetMapping("/health")
    public Map<String, Object> root() {
        return Map.of(
                "service", "aawaaz-backend",
                "status", "ok",
                "time", Instant.now().toString());
    }

    @GetMapping("/api/ping")
    public Map<String, String> ping() {
        return Map.of("message", "pong");
    }
}
