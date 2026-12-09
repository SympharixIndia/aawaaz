package com.sympharix.aawaaz.service;

import java.time.Duration;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.util.LinkedMultiValueMap;
import org.springframework.util.MultiValueMap;
import org.springframework.web.client.RestClient;

/**
 * Speech-to-text via the Sarvam hosted API (tuned for Indian languages). Keeps the API key
 * server-side; the app records audio and posts it to our {@code /api/stt}, which forwards it
 * here as multipart. If no key is set the endpoint reports "not configured" so the app falls
 * back to on-device speech recognition.
 */
@Service
public class SttService {

    private static final Logger log = LoggerFactory.getLogger(SttService.class);

    private final RestClient client;
    private final String apiKey;
    private final String model;
    private final String path;

    public SttService(
            @Value("${sarvam.base-url:https://api.sarvam.ai}") String baseUrl,
            @Value("${sarvam.api-key:}") String apiKey,
            @Value("${stt.model:saarika:v2}") String model,
            @Value("${stt.path:/speech-to-text}") String path) {
        JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory();
        factory.setReadTimeout(Duration.ofSeconds(15)); // audio upload + transcription
        this.client = RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
        this.apiKey = apiKey;
        this.model = model;
        this.path = path;
    }

    public boolean isConfigured() {
        return !apiKey.isBlank();
    }

    /** Transcribe WAV audio; returns the recognised text (may be empty for silence). */
    public String transcribe(byte[] audio, String languageCode) {
        MultiValueMap<String, Object> body = new LinkedMultiValueMap<>();
        body.add("model", model);
        if (languageCode != null && !languageCode.isBlank()) {
            body.add("language_code", languageCode);
        }
        body.add("file", new ByteArrayResource(audio) {
            @Override
            public String getFilename() {
                return "audio.wav";
            }
        });

        @SuppressWarnings("unchecked")
        Map<String, Object> resp = SarvamHttp.callOnceRetrying(() -> client.post()
                .uri(path)
                .header("api-subscription-key", apiKey)
                .contentType(MediaType.MULTIPART_FORM_DATA)
                .body(body)
                .retrieve()
                .body(Map.class));
        Object transcript = resp == null ? null : resp.get("transcript");
        String text = transcript == null ? "" : transcript.toString();
        log.debug("Sarvam STT -> {} chars", text.length());
        return text;
    }
}
