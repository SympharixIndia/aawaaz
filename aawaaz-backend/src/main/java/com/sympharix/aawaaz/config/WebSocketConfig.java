package com.sympharix.aawaaz.config;

import org.springframework.context.annotation.Configuration;
import org.springframework.web.socket.config.annotation.EnableWebSocket;
import org.springframework.web.socket.config.annotation.WebSocketConfigurer;
import org.springframework.web.socket.config.annotation.WebSocketHandlerRegistry;

import com.sympharix.aawaaz.web.SttStreamHandler;

/** Registers the realtime STT relay socket at {@code /ws/stt}. */
@Configuration
@EnableWebSocket
public class WebSocketConfig implements WebSocketConfigurer {

    private final SttStreamHandler sttStreamHandler;

    public WebSocketConfig(SttStreamHandler sttStreamHandler) {
        this.sttStreamHandler = sttStreamHandler;
    }

    @Override
    public void registerWebSocketHandlers(WebSocketHandlerRegistry registry) {
        registry.addHandler(sttStreamHandler, "/ws/stt").setAllowedOrigins("*");
    }
}
