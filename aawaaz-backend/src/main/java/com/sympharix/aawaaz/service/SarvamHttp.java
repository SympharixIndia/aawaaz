package com.sympharix.aawaaz.service;

import java.io.IOException;
import java.net.SocketTimeoutException;
import java.net.http.HttpTimeoutException;
import java.util.function.Supplier;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.client.ResourceAccessException;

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

    private SarvamHttp() {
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
