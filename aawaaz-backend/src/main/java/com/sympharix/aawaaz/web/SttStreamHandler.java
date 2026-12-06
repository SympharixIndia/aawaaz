package com.sympharix.aawaaz.web;

import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.WebSocket;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.Map;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.TimeUnit;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.BinaryMessage;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.AbstractWebSocketHandler;

import tools.jackson.databind.ObjectMapper;

/**
 * Relays realtime speech-to-text between the app and Sarvam, so the API key stays server-side.
 *
 * <p>App → this handler: binary PCM16 (16 kHz mono) frames, plus a text {@code {"event":"end"}}.
 * This handler → Sarvam ({@code wss://.../speech-to-text-realtime/ws}): wraps each PCM frame as
 * {@code {"event":"audio_input","audio":"<base64>"}}. Sarvam → app: we forward each
 * {@code transcript.partial}/{@code transcript.final} as {@code {"type":"partial|final","text":…}}.
 * Sarvam's server-side VAD decides end-of-speech. If no key is set the socket is closed so the app
 * falls back to the batch STT path.
 */
@Component
public class SttStreamHandler extends AbstractWebSocketHandler {

    private static final Logger log = LoggerFactory.getLogger(SttStreamHandler.class);

    private final String realtimeUrl;
    private final String apiKey;
    private final String model;
    private final ObjectMapper mapper;
    private final HttpClient http = HttpClient.newHttpClient();
    private final Map<String, WebSocket> sarvamBySession = new ConcurrentHashMap<>();

    public SttStreamHandler(
            @Value("${sarvam.realtime-url:wss://api.sarvam.ai/speech-to-text-realtime/ws}") String realtimeUrl,
            @Value("${sarvam.api-key:}") String apiKey,
            @Value("${stt.realtime-model:saaras:v4}") String model,
            ObjectMapper mapper) {
        this.realtimeUrl = realtimeUrl;
        this.apiKey = apiKey;
        this.model = model;
        this.mapper = mapper;
    }

    @Override
    public void afterConnectionEstablished(WebSocketSession session) throws Exception {
        if (apiKey.isBlank()) {
            session.close(CloseStatus.SERVICE_OVERLOAD.withReason("stt-not-configured"));
            return;
        }
        String lang = queryParam(session, "lang", "hi-IN");
        URI uri = URI.create(realtimeUrl
                + "?language_code=" + enc(lang)
                + "&model=" + enc(model)
                + "&encoding=linear16&sample_rate=16000&endpointing=vad&stream_type=balanced&mode=transcribe");
        try {
            WebSocket ws = http.newWebSocketBuilder()
                    .header("API-SUBSCRIPTION-KEY", apiKey)
                    .buildAsync(uri, new SarvamListener(session))
                    .get(8, TimeUnit.SECONDS);
            sarvamBySession.put(session.getId(), ws);
        } catch (Exception e) {
            log.warn("Sarvam realtime connect failed: {}", e.toString());
            session.close(CloseStatus.SERVER_ERROR.withReason("sarvam-connect-failed"));
        }
    }

    @Override
    protected void handleBinaryMessage(WebSocketSession session, BinaryMessage message) {
        WebSocket ws = sarvamBySession.get(session.getId());
        if (ws == null) {
            return;
        }
        byte[] pcm = new byte[message.getPayload().remaining()];
        message.getPayload().get(pcm);
        String audio = Base64.getEncoder().encodeToString(pcm);
        sendToSarvam(ws, "{\"event\":\"audio_input\",\"audio\":\"" + audio + "\"}");
    }

    @Override
    protected void handleTextMessage(WebSocketSession session, TextMessage message) {
        WebSocket ws = sarvamBySession.get(session.getId());
        if (ws != null && message.getPayload().contains("end")) {
            sendToSarvam(ws, "{\"event\":\"end\"}");
        }
    }

    @Override
    public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
        WebSocket ws = sarvamBySession.remove(session.getId());
        if (ws != null) {
            try {
                sendToSarvam(ws, "{\"event\":\"end\"}");
                ws.sendClose(WebSocket.NORMAL_CLOSURE, "done");
            } catch (Exception ignored) {
                // closing best-effort
            }
        }
    }

    /** JDK WebSocket requires serialised sends — wait for each to complete. */
    private synchronized void sendToSarvam(WebSocket ws, String text) {
        try {
            ws.sendText(text, true).get(2, TimeUnit.SECONDS);
        } catch (Exception e) {
            log.debug("Sarvam send failed: {}", e.toString());
        }
    }

    private static String enc(String s) {
        return URLEncoder.encode(s, StandardCharsets.UTF_8);
    }

    private static String queryParam(WebSocketSession session, String key, String fallback) {
        String q = session.getUri() == null ? null : session.getUri().getQuery();
        if (q != null) {
            for (String pair : q.split("&")) {
                int i = pair.indexOf('=');
                if (i > 0 && pair.substring(0, i).equals(key)) {
                    return pair.substring(i + 1);
                }
            }
        }
        return fallback;
    }

    /** Receives Sarvam events and forwards transcripts to the app session. */
    private final class SarvamListener implements WebSocket.Listener {
        private final WebSocketSession app;
        private final StringBuilder buf = new StringBuilder();

        private SarvamListener(WebSocketSession app) {
            this.app = app;
        }

        @Override
        public void onOpen(WebSocket ws) {
            ws.request(1);
        }

        @Override
        public CompletionStage<?> onText(WebSocket ws, CharSequence data, boolean last) {
            buf.append(data);
            if (last) {
                forward(buf.toString());
                buf.setLength(0);
            }
            ws.request(1);
            return null;
        }

        private void forward(String json) {
            try {
                @SuppressWarnings("unchecked")
                Map<String, Object> m = mapper.readValue(json, Map.class);
                String event = String.valueOf(m.getOrDefault("event", ""));
                if (event.startsWith("transcript")) {
                    String text = String.valueOf(m.getOrDefault("text", ""));
                    String type = event.endsWith("final") ? "final" : "partial";
                    if (app.isOpen()) {
                        synchronized (app) {
                            app.sendMessage(new TextMessage(
                                    mapper.writeValueAsString(Map.of("type", type, "text", text))));
                        }
                    }
                }
            } catch (Exception e) {
                log.debug("forward failed: {}", e.toString());
            }
        }

        @Override
        public CompletionStage<?> onClose(WebSocket ws, int statusCode, String reason) {
            try {
                if (app.isOpen()) {
                    app.close();
                }
            } catch (Exception ignored) {
                // best-effort
            }
            return null;
        }

        @Override
        public void onError(WebSocket ws, Throwable error) {
            log.warn("Sarvam realtime error: {}", error.toString());
        }
    }
}
