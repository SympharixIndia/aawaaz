package com.sympharix.aawaaz.web;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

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
 */
@RestController
@RequestMapping("/api/debug")
public class DebugController {

    private static final Logger convo = LoggerFactory.getLogger("aawaaz.conversation");

    private final boolean enabled;

    public DebugController(@Value("${debug.conversation:true}") boolean enabled) {
        this.enabled = enabled;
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
}
