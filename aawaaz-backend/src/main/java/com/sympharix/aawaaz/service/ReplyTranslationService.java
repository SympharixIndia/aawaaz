package com.sympharix.aawaaz.service;

import java.time.Duration;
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
 * Translates a <b>manager's reply</b> into the worker's language using the Sarvam chat LLM with a
 * workplace/HR domain prompt, so ambiguous words keep the right sense — e.g. "leave" = holiday
 * (छुट्टी), not foliage ("पत्तियाँ"). Falls back to the plain translate API on any problem
 * (no key, error, empty result), so a reply is always translated.
 *
 * <p>Used only on the manager-reply path (not the live kiosk turn), so its latency is off the
 * worker's critical path.
 */
@Service
public class ReplyTranslationService {

    private static final Logger log = LoggerFactory.getLogger(ReplyTranslationService.class);

    private final RestClient client;
    private final String apiKey;
    private final String model;
    private final String path;
    private final TranslationService fallback;

    public ReplyTranslationService(
            @Value("${sarvam.base-url:https://api.sarvam.ai}") String baseUrl,
            @Value("${sarvam.api-key:}") String apiKey,
            @Value("${intent.chat-model:sarvam-105b}") String model,
            @Value("${intent.chat-path:/v1/chat/completions}") String path,
            TranslationService fallback) {
        JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory();
        factory.setReadTimeout(Duration.ofSeconds(8));
        this.client = RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
        this.apiKey = apiKey;
        this.model = model;
        this.path = path;
        this.fallback = fallback;
    }

    public String translate(String text, String fromLang, String toLang) {
        if (text == null || text.isBlank() || toLang == null || toLang.equals(fromLang)
                || apiKey.isBlank()) {
            return fallback.translate(text, fromLang, toLang);
        }
        try {
            String system = ("""
                    You translate a short reply from a factory manager to a worker into %s.
                    It is a workplace/HR message — keep the HR sense of ambiguous words:
                    'leave'/'leaves' = holiday (छुट्टी / ছুটি), NOT foliage;
                    'advance' = salary advance; 'shift' = work shift.
                    Output ONLY the translation — no quotes, no notes.""")
                    .formatted(languageName(toLang));
            Map<String, Object> body = Map.of(
                    "model", model,
                    "temperature", 0.1,
                    "messages", List.of(
                            Map.of("role", "system", "content", system),
                            Map.of("role", "user", "content", text)));
            @SuppressWarnings("unchecked")
            Map<String, Object> resp = SarvamHttp.callOnceRetrying(() -> client.post()
                    .uri(path)
                    .header("api-subscription-key", apiKey)
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(body)
                    .retrieve()
                    .body(Map.class));
            String out = extractContent(resp);
            return (out != null && !out.isBlank())
                    ? out.trim()
                    : fallback.translate(text, fromLang, toLang);
        } catch (Exception e) {
            log.warn("Reply LLM translate failed, using fallback: {}", e.toString());
            return fallback.translate(text, fromLang, toLang);
        }
    }

    private static String languageName(String code) {
        return switch (code == null ? "" : code) {
            case "hi-IN" -> "Hindi";
            case "bn-IN" -> "Bengali";
            case "kn-IN" -> "Kannada";
            case "ta-IN" -> "Tamil";
            case "te-IN" -> "Telugu";
            case "od-IN" -> "Odia";
            case "en-IN" -> "English";
            default -> code;
        };
    }

    /** Pull choices[0].message.content out of an OpenAI-style chat response. */
    private static String extractContent(Map<String, Object> resp) {
        if (resp == null || !(resp.get("choices") instanceof List<?> choices) || choices.isEmpty()) {
            return null;
        }
        if (!(choices.get(0) instanceof Map<?, ?> choice)
                || !(choice.get("message") instanceof Map<?, ?> message)) {
            return null;
        }
        Object content = message.get("content");
        return content == null ? null : content.toString();
    }
}
