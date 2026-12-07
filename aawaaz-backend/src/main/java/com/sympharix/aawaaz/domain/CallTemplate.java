package com.sympharix.aawaaz.domain;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.Id;
import jakarta.persistence.Table;

/**
 * The per-language intro line read to a worker when a manager records a decision.
 * The dialer plays {@code introText} (with {@code {ticket}} replaced by the request id),
 * then the decision itself when the worker presses 1. Seeded in data.sql.
 */
@Entity
@Table(name = "call_templates")
public class CallTemplate {

    @Id
    @Column(name = "language_code")
    private String languageCode;

    @Column(name = "intro_text", nullable = false)
    private String introText;

    protected CallTemplate() {
        // JPA
    }

    public String getLanguageCode() {
        return languageCode;
    }

    public void setLanguageCode(String languageCode) {
        this.languageCode = languageCode;
    }

    public String getIntroText() {
        return introText;
    }

    public void setIntroText(String introText) {
        this.introText = introText;
    }
}
