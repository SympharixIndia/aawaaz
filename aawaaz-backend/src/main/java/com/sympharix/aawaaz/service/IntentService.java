package com.sympharix.aawaaz.service;

import java.time.Duration;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;

import com.sympharix.aawaaz.web.dto.IntentResponse;

import tools.jackson.databind.ObjectMapper;

/**
 * Classifies a worker's recognised speech into an intent (raise a request vs check a status)
 * and extracts the ticket number / problem text.
 *
 * <p><b>Hybrid.</b> When a Sarvam API key is configured, an LLM understands free natural speech
 * (and mixed languages) and returns a structured intent. On <i>any</i> problem — no key, a
 * network/timeout error, or an unparseable reply — it falls back to {@link #classifyByRules},
 * the keyword + numeral classifier that needs no key and always runs. So the kiosk works with
 * zero configuration and gets smarter when a key is present.
 */
@Service
public class IntentService {

    private static final Logger log = LoggerFactory.getLogger(IntentService.class);

    private static final String SYSTEM_PROMPT = """
            You classify a factory worker's message for a helpdesk kiosk. The worker speaks one of
            Hindi, Bengali, Kannada, Tamil, Telugu, Odia, or English. Respond with ONLY a JSON
            object, no prose, no markdown:
            {"intent": "RAISE_REQUEST" | "CHECK_STATUS", "ticketNumber": <integer or null>, "requestText": <string or null>, "category": <string or null>}
            - RAISE_REQUEST: the worker asks for something new or states a problem. Set requestText
              to a concise, cleaned version of their problem in the SAME language they used;
              ticketNumber null. Set category to EXACTLY one of:
                safety     - danger, accident, fire, injury, unsafe conditions
                health     - illness, pain, fever, feeling unwell, doctor
                early_exit - wants to leave work early / go early today
                leave      - day off, holiday, absence for one or more days
                advance    - salary advance, loan, money
                other      - anything else
            - CHECK_STATUS: the worker asks about an existing request/ticket. Set ticketNumber to
              the number if they say one (digits), otherwise null; requestText and category null.""";

    /** Valid category keys (must match the seeded categories). */
    private static final java.util.Set<String> CATEGORIES = java.util.Set.of(
            "safety", "health", "early_exit", "leave", "advance", "other");

    /** Lowercased signals that the worker is asking about an existing request (any language). */
    private static final List<String> STATUS_KEYWORDS = List.of(
            // English / romanised
            "status", "check", "update", "ticket", "what happened", "kya hua", "sthiti",
            "obostha", "kemon aache",
            // Hindi (Devanagari)
            "स्थिति", "टिकट", "स्टेटस", "क्या हुआ", "जाँच", "जांच", "अपडेट",
            // Bengali
            "স্ট্যাটাস", "টিকিট", "অবস্থা", "আপডেট");

    private static final Pattern NUMBER = Pattern.compile("\\d+");

    private final RestClient client;
    private final String apiKey;
    private final String chatModel;
    private final String chatPath;
    private final ObjectMapper mapper;

    public IntentService(
            @Value("${sarvam.base-url:https://api.sarvam.ai}") String baseUrl,
            @Value("${sarvam.api-key:}") String apiKey,
            @Value("${intent.chat-model:sarvam-m}") String chatModel,
            @Value("${intent.chat-path:/v1/chat/completions}") String chatPath,
            ObjectMapper mapper) {
        JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory();
        factory.setReadTimeout(Duration.ofSeconds(6)); // keep the kiosk snappy; fall back if slow
        this.client = RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
        this.apiKey = apiKey;
        this.chatModel = chatModel;
        this.chatPath = chatPath;
        this.mapper = mapper;
    }

    /**
     * Classify {@code text}, <b>rule-first</b> for speed: the instant keyword/number classifier
     * decides the intent. A <b>status check</b> returns immediately (no LLM round-trip). A
     * <b>request</b> then uses the LLM for the category + cleaned text when a key is set; on no
     * key / LLM failure it returns the rule result (the app categorises on-device).
     */
    public IntentResponse classify(String text, String languageCode) {
        if (text == null || text.isBlank()) {
            return IntentResponse.unknown();
        }
        IntentResponse rules = classifyByRules(text);
        if (IntentResponse.CHECK_STATUS.equals(rules.intent())) {
            return rules; // status checks don't need the LLM
        }
        if (!apiKey.isBlank()) {
            IntentResponse llm = classifyByLlm(text);
            if (llm != null) {
                return llm;
            }
        }
        return rules;
    }

    // --- LLM path -----------------------------------------------------------------------------

    /** Ask the Sarvam chat model to classify; returns null on any failure (→ caller uses rules). */
    private IntentResponse classifyByLlm(String text) {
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
            log.warn("Sarvam intent LLM failed, falling back to rules: {}", e.toString());
            return null;
        }
    }

    /** Pull {@code choices[0].message.content} out of an OpenAI-style chat response. */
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

    /**
     * Parse the model's JSON reply into an {@link IntentResponse}. Tolerant of surrounding prose
     * or ``` fences. Returns null if it can't be mapped to a known intent (→ caller uses rules).
     * Package-private for unit testing without a network call.
     */
    IntentResponse fromLlmContent(String content, String originalText) {
        String json = extractJsonObject(content);
        if (json == null) {
            return null;
        }
        try {
            @SuppressWarnings("unchecked")
            Map<String, Object> obj = mapper.readValue(json, Map.class);
            String intent = String.valueOf(obj.get("intent")).trim().toUpperCase(Locale.ROOT);
            if (intent.contains("CHECK")) {
                return IntentResponse.checkStatus(toInt(obj.get("ticketNumber")));
            }
            if (intent.contains("RAISE")) {
                Object rt = obj.get("requestText");
                String requestText = (rt != null && !rt.toString().isBlank())
                        ? rt.toString().trim()
                        : originalText.trim();
                Object cat = obj.get("category");
                String category = cat == null ? null : cat.toString().trim().toLowerCase(Locale.ROOT);
                if (category != null && !CATEGORIES.contains(category)) {
                    category = null; // unknown value → let the app categorise
                }
                return IntentResponse.raiseRequest(requestText, category);
            }
            return null;
        } catch (Exception e) {
            log.warn("Could not parse intent JSON from LLM: {}", e.toString());
            return null;
        }
    }

    /** The substring from the first '{' to the last '}', or null. */
    private static String extractJsonObject(String s) {
        int start = s.indexOf('{');
        int end = s.lastIndexOf('}');
        return (start >= 0 && end > start) ? s.substring(start, end + 1) : null;
    }

    private static Integer toInt(Object o) {
        if (o instanceof Number n) {
            return n.intValue();
        }
        if (o instanceof String s) {
            Matcher m = NUMBER.matcher(s);
            if (m.find()) {
                try {
                    return Integer.parseInt(m.group());
                } catch (NumberFormatException ignored) {
                    return null;
                }
            }
        }
        return null;
    }

    // --- Rule fallback (always available, no key) ---------------------------------------------

    /** Keyword + numeral classifier. */
    public IntentResponse classifyByRules(String text) {
        if (text == null || text.isBlank()) {
            return IntentResponse.unknown();
        }
        String normalized = normalizeDigits(text).toLowerCase(Locale.ROOT);
        Integer ticket = firstNumber(normalized);
        boolean statusKeyword = STATUS_KEYWORDS.stream().anyMatch(normalized::contains);
        boolean justANumber = normalized.trim().matches("\\d+");

        if (statusKeyword || justANumber) {
            return IntentResponse.checkStatus(ticket);
        }
        return IntentResponse.raiseRequest(text.trim());
    }

    /** Map Devanagari and Bengali digits to ASCII so numbers are extractable. */
    static String normalizeDigits(String s) {
        StringBuilder sb = new StringBuilder(s.length());
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c >= '०' && c <= '९') {          // Devanagari ०-९
                sb.append((char) ('0' + (c - '०')));
            } else if (c >= '০' && c <= '৯') {   // Bengali ০-৯
                sb.append((char) ('0' + (c - '০')));
            } else {
                sb.append(c);
            }
        }
        return sb.toString();
    }

    /** First run of ASCII digits in {@code s} as an int, or null. */
    static Integer firstNumber(String s) {
        Matcher m = NUMBER.matcher(s);
        if (m.find()) {
            try {
                return Integer.parseInt(m.group());
            } catch (NumberFormatException e) {
                return null;
            }
        }
        return null;
    }
}
