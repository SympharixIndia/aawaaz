package com.sympharix.aawaaz.web;

import java.util.Base64;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import com.sympharix.aawaaz.service.SttService;
import com.sympharix.aawaaz.web.dto.SttRequest;

import jakarta.validation.Valid;

/** Cloud speech-to-text (Sarvam). 503 when not configured/unavailable → app uses device STT. */
@RestController
@RequestMapping("/api/stt")
public class SttController {

    private static final Logger log = LoggerFactory.getLogger(SttController.class);

    private final SttService stt;

    public SttController(SttService stt) {
        this.stt = stt;
    }

    @PostMapping
    public Map<String, String> transcribe(@Valid @RequestBody SttRequest request) {
        if (!stt.isConfigured()) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "STT not configured");
        }
        final byte[] audio;
        try {
            audio = Base64.getDecoder().decode(request.audioBase64());
        } catch (IllegalArgumentException e) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Invalid audio");
        }
        try {
            return Map.of("text", stt.transcribe(audio, request.languageCode()));
        } catch (Exception e) {
            log.warn("Sarvam STT failed: {}", e.toString());
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "STT unavailable");
        }
    }
}
