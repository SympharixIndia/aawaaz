package com.sympharix.aawaaz.service;

import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import org.springframework.stereotype.Service;

import com.sympharix.aawaaz.web.dto.IntentResponse;

/**
 * Classifies a worker's recognised speech into an intent (raise a request vs check a status)
 * and extracts the ticket number / problem text.
 *
 * <p>V6-1 is the <b>rule-based</b> classifier: keyword + numeral matching across Hindi, Bengali,
 * and English. It needs no API key and always runs. V6-2 adds an LLM path on top that falls back
 * to {@link #classifyByRules} on any error, so this remains the safety net.
 */
@Service
public class IntentService {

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

    /** Classify {@code text}. {@code languageCode} is accepted for the LLM path (V6-2). */
    public IntentResponse classify(String text, String languageCode) {
        return classifyByRules(text);
    }

    /** The always-available rule-based classifier (keywords + numerals). */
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
