package com.sympharix.aawaaz.web;

import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import com.sympharix.aawaaz.service.SarvamDiagnosticsService;
import com.sympharix.aawaaz.web.dto.DebugEventRequest;

/**
 * Live conversation trace for debugging the kiosk voice flow. The app posts one event per step
 * and we print it to the server log, so the whole exchange is visible in the backend terminal:
 *
 * <pre>
 *   CONVO | SAY     | Namaste Ramesh. Please tell me what you need.
 *   CONVO | HEARD   | mujhe kal chhutti chahiye
 *   CONVO | INTENT  | RAISE_REQUEST text="needs leave tomorrow"
 *   CONVO | ACTION  | created ticket #5 (leave, NORMAL)
 * </pre>
 *
 * Toggle with {@code debug.conversation} (env {@code DEBUG_CONVERSATION}); on by default.
 *
 * <p>Also serves {@code GET /api/debug/sarvam}: a live health probe of the Sarvam features whose
 * result (status / latency / error per feature) comes back in the HTTP response — so Sarvam issues
 * (rate-limit, bad key, timeout, stale connection) can be diagnosed from a browser/curl without
 * server-log access.
 */
@RestController
@RequestMapping("/api/debug")
public class DebugController {

    private static final Logger convo = LoggerFactory.getLogger("aawaaz.conversation");

    private final boolean enabled;
    private final SarvamDiagnosticsService diagnostics;

    public DebugController(
            @Value("${debug.conversation:true}") boolean enabled,
            SarvamDiagnosticsService diagnostics) {
        this.enabled = enabled;
        this.diagnostics = diagnostics;
    }

    @PostMapping("/event")
    public void event(@RequestBody DebugEventRequest req) {
        if (!enabled) {
            return;
        }
        String role = req.role() == null ? "" : req.role().toUpperCase();
        String message = req.message() == null ? "" : req.message();
        convo.info("CONVO | {} | {}", String.format("%-7s", role), message);
    }

    /** Live Sarvam health probe; outcome is in the response body (no secrets). 404 when disabled. */
    @GetMapping("/sarvam")
    public Map<String, Object> sarvam() {
        if (!enabled) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "debug disabled");
        }
        return diagnostics.probeAll();
    }
}
