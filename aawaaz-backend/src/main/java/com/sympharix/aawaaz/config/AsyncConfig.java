package com.sympharix.aawaaz.config;

import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableAsync;

/**
 * Enables {@code @Async} so the decision call to a worker runs off the manager's save
 * request — a slow or failing dial never delays or breaks the dashboard update.
 */
@Configuration
@EnableAsync
public class AsyncConfig {
}
