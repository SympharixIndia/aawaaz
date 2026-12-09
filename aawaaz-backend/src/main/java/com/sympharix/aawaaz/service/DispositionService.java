package com.sympharix.aawaaz.service;

import java.time.Duration;
import java.util.List;
import java.util.Locale;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;

import com.sympharix.aawaaz.domain.RequestStatus;
import com.sympharix.aawaaz.web.dto.DispositionResponse;

import tools.jackson.databind.ObjectMapper;

/**
 * Parses a manager's spoken disposition (English) into a reply {@code comment} plus the
 * {@link RequestStatus} they indicated. Separates the <i>message to the worker</i> from the
 * <i>status command</i> ("mark it resolved" is dropped from the comment).
 *
 * <p><b>Hybrid, like {@code IntentService}.</b> With a Sarvam key the chat LLM does the parse; on
 * any problem (no key, network error, unparseable reply) it falls back to English keyword rules
 * for the status and keeps the full transcript as the comment. The manager always reviews the
 * result before saving, so a rough parse is harmless.
 */
@Service
public class DispositionService {

    private static final Logger log = LoggerFactory.getLogger(DispositionService.class);

    private static final String SYSTEM_PROMPT = """
            You parse a factory supervisor's spoken decision on a worker's request. The supervisor
            speaks English. Respond with ONLY a JSON object, no prose, no markdown:
            {"status": "OPEN" | "IN_PROGRESS" | "RESOLVED" | "NONE", "comment": <string>}
            - status: the ticket status the supervisor indicates. Approving OR rejecting a request
              means it is decided -> RESOLVED. "working on it / looking into it" -> IN_PROGRESS.
              "keep it open / still pending" -> OPEN. If they do not indicate a status -> NONE.
            - comment: the message to convey to the worker, in English, WITHOUT the status command
              words (drop things like "mark it resolved"); keep the actual decision/instruction.
              If there is no message, use an empty string.""";

    /** English signals for each status, checked in order (first match wins). */
    private static final List<String> RESOLVED_WORDS = List.of(
            "resolv", "approv", "reject", "declin", "denied", "deny", "grant",
            "sanction", "accept", "done", "complete", "closed", "close it");
    private static final List<String> IN_PROGRESS_WORDS = List.of(
            "in progress", "working", "look into", "looking into", "will check",
            "checking", "processing", "under review");
    private static final List<String> OPEN_WORDS = List.of(
            "reopen", "keep it open", "still open", "pending", "on hold", "hold it");

    private final RestClient client;
    private final String apiKey;
    private final String chatModel;
    private final String chatPath;
    private final ObjectMapper mapper;

    public DispositionService(
            @Value("${sarvam.base-url:https://api.sarvam.ai}") String baseUrl,
            @Value("${sarvam.api-key:}") String apiKey,
            @Value("${intent.chat-model:sarvam-105b}") String chatModel,
            @Value("${intent.chat-path:/v1/chat/completions}") String chatPath,
            ObjectMapper mapper) {
        JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory();
        factory.setReadTimeout(Duration.ofSeconds(8));
        this.client = RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
        this.apiKey = apiKey;
        this.chatModel = chatModel;
        this.chatPath = chatPath;
        this.mapper = mapper;
    }

    /** Parse {@code text}; LLM first when a key is set, else keyword rules + full transcript. */
    public DispositionResponse parse(String text) {
        if (text == null || text.isBlank()) {
            return new DispositionResponse(null, "");
        }
        if (!apiKey.isBlank()) {
            DispositionResponse llm = parseByLlm(text);
            if (llm != null) {
                return llm;
            }
        }
        return new DispositionResponse(statusByRules(text), text.trim());
    }

    // --- LLM path -----------------------------------------------------------------------------

    private DispositionResponse parseByLlm(String text) {
        try {
            Map<String, Object> body = Map.of(
                    "model", chatModel,
                    "temperature", 0.1,
                    "messages", List.of(
                            Map.of("role", "system", "content", SYSTEM_PROMPT),
                            Map.of("role", "user", "content", text)));
            @SuppressWarnings("unchecked")
            Map<String, Object> resp = SarvamHttp.callOnceRetrying(() -> client.post()
                    .uri(chatPath)
                    .header("api-subscription-key", apiKey)
                    .contentType(MediaType.APPLICATION_JSON)
                    .body(body)
                    .retrieve()
                    .body(Map.class));
            String content = extractContent(resp);
            if (content == null || content.isBlank()) {
                return null;
            }
            return fromLlmContent(content, text);
        } catch (Exception e) {
            log.warn("Sarvam disposition LLM failed, falling back to rules: {}", e.toString());
            return null;
        }
    }

    /** Parse the model's JSON reply. Package-private for unit testing without a network call. */
    DispositionResponse fromLlmContent(String content, String originalText) {
        String json = extractJsonObject(content);
        if (json == null) {
            return null;
        }
        try {
            @SuppressWarnings("unchecked")
            Map<String, Object> obj = mapper.readValue(json, Map.class);
            RequestStatus status = toStatus(obj.get("status"));
            Object c = obj.get("comment");
            String comment = (c == null) ? "" : c.toString().trim();
            return new DispositionResponse(status, comment);
        } catch (Exception e) {
            log.warn("Could not parse disposition JSON from LLM: {}", e.toString());
            return null;
        }
    }

    private static RequestStatus toStatus(Object value) {
        if (value == null) {
            return null;
        }
        String s = value.toString().trim().toUpperCase(Locale.ROOT);
        return switch (s) {
            case "OPEN" -> RequestStatus.OPEN;
            case "IN_PROGRESS" -> RequestStatus.IN_PROGRESS;
            case "RESOLVED" -> RequestStatus.RESOLVED;
            default -> null; // "NONE" or anything unexpected → keep current status
        };
    }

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

    private static String extractJsonObject(String s) {
        int start = s.indexOf('{');
        int end = s.lastIndexOf('}');
        return (start >= 0 && end > start) ? s.substring(start, end + 1) : null;
    }

    // --- Rule fallback (no key) ---------------------------------------------------------------

    /** English keyword status detection; null when nothing matches. Package-private for tests. */
    RequestStatus statusByRules(String text) {
        String t = text.toLowerCase(Locale.ROOT);
        if (RESOLVED_WORDS.stream().anyMatch(t::contains)) {
            return RequestStatus.RESOLVED;
        }
        if (IN_PROGRESS_WORDS.stream().anyMatch(t::contains)) {
            return RequestStatus.IN_PROGRESS;
        }
        if (OPEN_WORDS.stream().anyMatch(t::contains)) {
            return RequestStatus.OPEN;
        }
        return null;
    }
}
