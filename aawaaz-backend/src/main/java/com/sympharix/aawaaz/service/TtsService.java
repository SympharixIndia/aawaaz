package com.sympharix.aawaaz.service;

import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;

/**
 * Text-to-speech via Sarvam (Bulbul). Returns base64 WAV for the app to play. The key stays
 * server-side; 503 when not configured / on error so the app falls back to device TTS.
 * Model / speaker / sample rate are configurable (SARVAM_TTS_*).
 */
@Service
public class TtsService {

    private static final Logger log = LoggerFactory.getLogger(TtsService.class);

    private final RestClient client;
    private final String apiKey;
    private final String model;
    private final String speaker;
    private final int sampleRate;
    private final String path;

    public TtsService(
            @Value("${sarvam.base-url:https://api.sarvam.ai}") String baseUrl,
            @Value("${sarvam.api-key:}") String apiKey,
            @Value("${tts.model:bulbul:v3}") String model,
            @Value("${tts.speaker:}") String speaker,
            @Value("${tts.sample-rate:22050}") int sampleRate,
            @Value("${tts.path:/text-to-speech}") String path) {
        JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory();
        factory.setReadTimeout(Duration.ofSeconds(10));
        this.client = RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
        this.apiKey = apiKey;
        this.model = model;
        this.speaker = speaker;
        this.sampleRate = sampleRate;
        this.path = path;
    }

    public boolean isConfigured() {
        return !apiKey.isBlank();
    }

    /** Synthesise {@code text}; returns base64 WAV, or null if nothing usable came back. */
    public String synthesize(String text, String languageCode) {
        Map<String, Object> body = new LinkedHashMap<>();
        body.put("text", text);
        body.put("language_code", languageCode);
        body.put("model", model);
        body.put("speech_sample_rate", sampleRate);
        if (speaker != null && !speaker.isBlank()) {
            body.put("speaker", speaker);
        }
        @SuppressWarnings("unchecked")
        Map<String, Object> resp = SarvamHttp.callOnceRetrying(() -> client.post()
                .uri(path)
                .header("api-subscription-key", apiKey)
                .contentType(MediaType.APPLICATION_JSON)
                .body(body)
                .retrieve()
                .body(Map.class));
        if (resp != null && resp.get("audios") instanceof List<?> audios && !audios.isEmpty()) {
            Object first = audios.get(0);
            return first == null ? null : first.toString();
        }
        log.warn("Sarvam TTS returned no audio");
        return null;
    }
}
