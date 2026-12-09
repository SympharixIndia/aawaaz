package com.sympharix.aawaaz.service;

import java.net.SocketTimeoutException;
import java.net.http.HttpTimeoutException;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;
import java.util.function.Supplier;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientResponseException;

/**
 * Live health probes for the Sarvam-backed features. Makes one tiny real call to each of
 * translate, the chat LLM, and TTS, and reports the outcome <b>in the HTTP response</b> — so the
 * exact failure (429 / quota, 401 bad key, timeout, stale connection, or "2xx but empty") is
 * visible from a browser/curl <i>without</i> access to server logs.
 *
 * <p>Never returns the API key or any secret — only whether a key is present and, per feature:
 * {@code ok}, latency {@code ms}, the upstream HTTP {@code status} (when a response came back),
 * an {@code errorType} ({@code timeout} / {@code connection}) for transport failures, and a short
 * {@code error} string. Exposed via {@code GET /api/debug/sarvam} behind the debug flag.
 */
@Service
public class SarvamDiagnosticsService {

    private final RestClient client;
    private final String baseUrl;
    private final String apiKey;
    private final String translateModel;
    private final String chatModel;
    private final String chatPath;
    private final String ttsModel;
    private final String ttsPath;
    private final String ttsSpeaker;
    private final int ttsSampleRate;

    public SarvamDiagnosticsService(
            @Value("${sarvam.base-url:https://api.sarvam.ai}") String baseUrl,
            @Value("${sarvam.api-key:}") String apiKey,
            @Value("${sarvam.model:sarvam-translate:v1}") String translateModel,
            @Value("${intent.chat-model:sarvam-105b}") String chatModel,
            @Value("${intent.chat-path:/v1/chat/completions}") String chatPath,
            @Value("${tts.model:bulbul:v3}") String ttsModel,
            @Value("${tts.path:/text-to-speech}") String ttsPath,
            @Value("${tts.speaker:}") String ttsSpeaker,
            @Value("${tts.sample-rate:22050}") int ttsSampleRate) {
        JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory();
        // Generous so a slow-but-working call still reports (high ms) instead of looking timed out.
        factory.setReadTimeout(Duration.ofSeconds(20));
        this.client = RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
        this.baseUrl = baseUrl;
        this.apiKey = apiKey;
        this.translateModel = translateModel;
        this.chatModel = chatModel;
        this.chatPath = chatPath;
        this.ttsModel = ttsModel;
        this.ttsPath = ttsPath;
        this.ttsSpeaker = ttsSpeaker;
        this.ttsSampleRate = ttsSampleRate;
    }

    /** Probes each Sarvam feature and returns a readable summary (no secrets). */
    public Map<String, Object> probeAll() {
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("baseUrl", baseUrl);
        out.put("keyConfigured", !apiKey.isBlank());
        out.put("chatModel", chatModel);
        out.put("translateModel", translateModel);
        out.put("ttsModel", ttsModel);
        if (apiKey.isBlank()) {
            out.put("note", "SARVAM_API_KEY is not set on this instance — every Sarvam feature falls back.");
            return out;
        }

        out.put("translate", probe(
                () -> post("/translate", Map.of(
                        "input", "नमस्ते",
                        "source_language_code", "hi-IN",
                        "target_language_code", "en-IN",
                        "model", translateModel)),
                body -> isBlankValue(body.get("translated_text")) ? "no 'translated_text' in body" : null));

        out.put("chatLlm", probe(
                () -> post(chatPath, Map.of(
                        "model", chatModel,
                        "messages", List.of(Map.of("role", "user", "content", "ping")))),
                body -> body.get("choices") instanceof List<?> c && !c.isEmpty() ? null : "no 'choices' in body"));

        Map<String, Object> ttsBody = new LinkedHashMap<>();
        ttsBody.put("text", "नमस्ते");
        ttsBody.put("language_code", "hi-IN");
        ttsBody.put("model", ttsModel);
        ttsBody.put("speech_sample_rate", ttsSampleRate);
        if (ttsSpeaker != null && !ttsSpeaker.isBlank()) {
            ttsBody.put("speaker", ttsSpeaker);
        }
        out.put("tts", probe(
                () -> post(ttsPath, ttsBody),
                body -> body.get("audios") instanceof List<?> a && !a.isEmpty() ? null : "no 'audios' in body"));

        return out;
    }

    @SuppressWarnings("unchecked")
    private Map<String, Object> post(String uri, Map<String, Object> body) {
        return client.post()
                .uri(uri)
                .header("api-subscription-key", apiKey)
                .contentType(MediaType.APPLICATION_JSON)
                .body(body)
                .retrieve()
                .body(Map.class);
    }

    /**
     * Runs one probe, classifying the outcome without throwing. {@code check} returns null if a 2xx
     * body is usable, else a short reason the 2xx response is not usable.
     */
    private Map<String, Object> probe(Supplier<Map<String, Object>> call,
            Function<Map<String, Object>, String> check) {
        Map<String, Object> r = new LinkedHashMap<>();
        long t0 = System.currentTimeMillis();
        try {
            Map<String, Object> body = call.get();
            r.put("ms", System.currentTimeMillis() - t0);
            String problem = (body == null) ? "empty response body" : check.apply(body);
            if (problem == null) {
                r.put("ok", true);
            } else {
                r.put("ok", false);
                r.put("error", "HTTP 2xx but " + problem);
            }
        } catch (RestClientResponseException e) {
            // Sarvam answered with a non-2xx — the status + body are the whole story (429/401/5xx).
            r.put("ok", false);
            r.put("ms", System.currentTimeMillis() - t0);
            r.put("status", e.getStatusCode().value());
            String b = e.getResponseBodyAsString();
            r.put("error", b.isBlank() ? e.getStatusText() : (b.length() > 300 ? b.substring(0, 300) : b));
        } catch (ResourceAccessException e) {
            // Transport failure — no HTTP status. Distinguish a read timeout from a dead connection.
            Throwable cause = e.getCause();
            boolean timeout = cause instanceof HttpTimeoutException || cause instanceof SocketTimeoutException;
            r.put("ok", false);
            r.put("ms", System.currentTimeMillis() - t0);
            r.put("errorType", timeout ? "timeout" : "connection");
            r.put("error", cause == null ? e.toString() : cause.toString());
        } catch (Exception e) {
            r.put("ok", false);
            r.put("ms", System.currentTimeMillis() - t0);
            r.put("error", e.toString());
        }
        return r;
    }

    private static boolean isBlankValue(Object v) {
        return v == null || v.toString().isBlank();
    }
}
