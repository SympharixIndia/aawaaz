package com.sympharix.aawaaz.service;

import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.MediaType;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.scheduling.annotation.Async;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;

import com.sympharix.aawaaz.domain.CallTemplate;
import com.sympharix.aawaaz.domain.User;
import com.sympharix.aawaaz.repository.CallTemplateRepository;
import com.sympharix.aawaaz.repository.RequestRepository;

/**
 * Places an automated voice call to a worker when a manager records a decision, via the
 * external dialer service. The call plays a per-language intro (ticket number substituted),
 * then the decision in the worker's language when the worker presses 1.
 *
 * <p>The dialer host comes from {@code CALL_SERVICE_URL} in the environment and is never
 * committed. When it is blank the feature is off and this is a no-op, so local runs and tests
 * never dial real phones. The call runs async and swallows failures — a telephony hiccup must
 * never fail or delay the manager's dashboard save.
 */
@Service
public class CallService {

    private static final Logger log = LoggerFactory.getLogger(CallService.class);
    private static final String DEFAULT_LANGUAGE = "en-IN";
    private static final String FALLBACK_INTRO =
            "The supervisor has made a decision on your request number {ticket}. "
                    + "Press 1 to hear the decision.";

    private final RestClient client; // null when the dialer URL isn't configured
    private final String path;
    private final String apiToken; // bearer token for the dialer (blank → no auth header)
    private final CallTemplateRepository templates;
    private final RequestRepository requests;

    public CallService(
            @Value("${call.base-url:}") String baseUrl,
            @Value("${call.path:/v1/calls}") String path,
            @Value("${call.api-token:}") String apiToken,
            @Value("${call.timeout-seconds:10}") int timeoutSeconds,
            CallTemplateRepository templates,
            RequestRepository requests) {
        this.path = path;
        this.apiToken = apiToken;
        this.templates = templates;
        this.requests = requests;
        if (baseUrl != null && !baseUrl.isBlank()) {
            JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory();
            factory.setReadTimeout(Duration.ofSeconds(timeoutSeconds));
            this.client = RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
        } else {
            this.client = null;
        }
    }

    /** True when a dialer URL is configured (otherwise calling is a no-op). */
    public boolean isConfigured() {
        return client != null;
    }

    /**
     * Dials {@code worker} and, on success, stamps {@code notified_at}/{@code notified_text}
     * on the request. Safe to call unconditionally — guards on config and a usable phone.
     */
    @Async
    public void notifyDecision(User worker, Long requestId, String decisionText) {
        if (!isConfigured()) {
            log.debug("Decision call skipped (dialer not configured) for request #{}", requestId);
            return;
        }
        final String to = toNumber(worker);
        if (to == null) {
            log.info("Decision call skipped (no phone) for worker #{}, request #{}",
                    worker.getId(), requestId);
            return;
        }
        try {
            RestClient.RequestBodySpec spec = client.post()
                    .uri(path)
                    .contentType(MediaType.APPLICATION_JSON);
            if (apiToken != null && !apiToken.isBlank()) {
                spec = spec.header("Authorization", "Bearer " + apiToken);
            }
            spec.body(buildBody(worker, requestId, decisionText))
                    .retrieve()
                    .toBodilessEntity();
            requests.markNotified(requestId, Instant.now(), decisionText);
            log.info("Placed decision call for request #{} to worker #{}",
                    requestId, worker.getId());
        } catch (RuntimeException e) {
            log.warn("Decision call for request #{} failed: {}", requestId, e.toString());
        }
    }

    /** E.164-ish dial string, or null if the worker has no usable phone on file. */
    String toNumber(User worker) {
        final String cc = worker.getPhoneCountryCode();
        final String pn = worker.getPhoneNumber();
        if (cc == null || cc.isBlank() || pn == null || pn.isBlank()) {
            return null;
        }
        return cc.trim() + pn.trim();
    }

    /** The intro line for a language, with {@code {ticket}} filled; falls back to English. */
    String introFor(String language, Long ticketNo) {
        final String tpl = templates.findById(language == null ? DEFAULT_LANGUAGE : language)
                .map(CallTemplate::getIntroText)
                .or(() -> templates.findById(DEFAULT_LANGUAGE).map(CallTemplate::getIntroText))
                .orElse(FALLBACK_INTRO);
        return tpl.replace("{ticket}", String.valueOf(ticketNo));
    }

    /** The exact JSON body the dialer expects (note the snake_case {@code decision_text}). */
    Map<String, Object> buildBody(User worker, Long ticketNo, String decisionText) {
        final Map<String, Object> body = new LinkedHashMap<>();
        body.put("to", toNumber(worker));
        body.put("language", worker.getLanguageCode());
        body.put("text", introFor(worker.getLanguageCode(), ticketNo));
        body.put("decision_text", decisionText);
        return body;
    }
}
