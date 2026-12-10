package com.sympharix.aawaaz.service;

import java.io.IOException;
import java.net.SocketTimeoutException;
import java.net.http.HttpClient;
import java.net.http.HttpTimeoutException;
import java.time.Duration;
import java.util.function.Supplier;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.web.client.ResourceAccessException;
import org.springframework.web.client.RestClient;

/**
 * Runs a Sarvam HTTP call with a single retry when the connection fails <b>before any response
 * arrives</b> — e.g. a pooled TLS connection to {@code api.sarvam.ai} that went stale (reset /
 * closed) after sitting idle. The JDK HTTP client evicts the dead connection, so the one retry
 * runs on a fresh one.
 *
 * <p>This is the structural fix for the "works after a server restart, then silently falls back to
 * device STT/TTS and untranslated text after a while" problem: a restart only helps because it
 * opens fresh connections, so recovering <i>per call</i> removes the need to restart at all. It is
 * independent of how/where the process is launched (no reliance on JVM keep-alive flags).
 *
 * <p>Deliberately does <b>not</b> retry:
 * <ul>
 *   <li><b>read timeouts</b> ({@link HttpTimeoutException} / {@link SocketTimeoutException}) — Sarvam
 *       may have already accepted the request and be mid-processing, so retrying a metered call
 *       could double usage;</li>
 *   <li><b>HTTP error responses</b> (4xx/5xx) — those surface as {@code RestClientResponseException},
 *       not {@link ResourceAccessException}, so they never enter this path and the caller's existing
 *       handling/fallback applies unchanged.</li>
 * </ul>
 */
final class SarvamHttp {

    private static final Logger log = LoggerFactory.getLogger(SarvamHttp.class);

    /**
     * Cap on establishing a TCP/TLS connection to Sarvam. Without it, a connection to a drained /
     * blackholed IP (e.g. a stale DNS-cached load-balancer IP) hangs for the full read timeout
     * before failing; 5s makes it fail fast and fall back quickly instead of freezing the kiosk.
     */
    private static final Duration CONNECT_TIMEOUT = Duration.ofSeconds(5);

    private SarvamHttp() {
    }

    /**
     * A {@link RestClient} for Sarvam with both a connect timeout (fail fast on a dead IP) and the
     * given read timeout. Every Sarvam service builds its client through here so the timeout policy
     * is consistent in one place.
     */
    static RestClient restClient(String baseUrl, Duration readTimeout) {
        // Pin HTTP/1.1. On HTTP/2 the JDK client multiplexes one long-lived connection to
        // api.sarvam.ai and reuses it; if that connection silently wedges (peer half-close /
        // GOAWAY), every later request hangs on a dead stream until the read timeout — a reused
        // connection has no new connect (connect timeout can't help) and no DNS re-resolve (TTL
        // cap can't help), which is exactly the "all calls time out at the read limit after an
        // hour, only a restart fixes it" symptom. HTTP/1.1 connections are discarded when broken
        // and the keep-alive timeout actually recycles idle ones. (FaceService pins h1 too.)
        HttpClient http = HttpClient.newBuilder()
                .version(HttpClient.Version.HTTP_1_1)
                .connectTimeout(CONNECT_TIMEOUT)
                .build();
        JdkClientHttpRequestFactory factory = new JdkClientHttpRequestFactory(http);
        factory.setReadTimeout(readTimeout);
        return RestClient.builder().baseUrl(baseUrl).requestFactory(factory).build();
    }

    /** Executes {@code call}, retrying exactly once on a pre-response connection failure. */
    static <T> T callOnceRetrying(Supplier<T> call) {
        try {
            return call.get();
        } catch (ResourceAccessException e) {
            if (!isRetriablePreResponseFailure(e)) {
                throw e;
            }
            log.warn("Sarvam connection failed before any response ({}); retrying once on a fresh connection",
                    e.getCause() == null ? e.toString() : e.getCause().toString());
            return call.get(); // the dead pooled connection has been evicted; this opens a new one
        }
    }

    /** True only for a connection-level failure with no response bytes yet (safe to retry). */
    private static boolean isRetriablePreResponseFailure(ResourceAccessException e) {
        Throwable cause = e.getCause();
        if (!(cause instanceof IOException)) {
            return false;
        }
        // A read timeout means the request was sent and may be processing — don't double it up.
        return !(cause instanceof HttpTimeoutException || cause instanceof SocketTimeoutException);
    }
}
