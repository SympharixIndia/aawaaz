package com.sympharix.aawaaz.web;

import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.server.ResponseStatusException;

import com.sympharix.aawaaz.service.TtsService;
import com.sympharix.aawaaz.web.dto.TtsRequest;

import jakarta.validation.Valid;

/** Text-to-speech (Sarvam). Returns base64 WAV; 503 when not configured/unavailable → device TTS. */
@RestController
@RequestMapping("/api/tts")
public class TtsController {

    private static final Logger log = LoggerFactory.getLogger(TtsController.class);

    private final TtsService tts;

    public TtsController(TtsService tts) {
        this.tts = tts;
    }

    @PostMapping
    public Map<String, String> convert(@Valid @RequestBody TtsRequest request) {
        if (!tts.isConfigured()) {
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "TTS not configured");
        }
        try {
            String audio = tts.synthesize(request.text(), request.languageCode());
            if (audio == null || audio.isBlank()) {
                throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "TTS empty");
            }
            return Map.of("audioBase64", audio);
        } catch (ResponseStatusException e) {
            throw e;
        } catch (Exception e) {
            log.warn("Sarvam TTS failed: {}", e.toString());
            throw new ResponseStatusException(HttpStatus.SERVICE_UNAVAILABLE, "TTS unavailable");
        }
    }
}
