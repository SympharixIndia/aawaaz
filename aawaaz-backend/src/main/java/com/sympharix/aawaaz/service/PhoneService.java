package com.sympharix.aawaaz.service;

import java.util.Optional;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import com.sympharix.aawaaz.domain.Category;
import com.sympharix.aawaaz.domain.Request;
import com.sympharix.aawaaz.domain.Urgency;
import com.sympharix.aawaaz.domain.User;
import com.sympharix.aawaaz.domain.UserType;
import com.sympharix.aawaaz.repository.CategoryRepository;
import com.sympharix.aawaaz.repository.UserRepository;
import com.sympharix.aawaaz.web.dto.CreateRequestRequest;
import com.sympharix.aawaaz.web.dto.IntentResponse;
import com.sympharix.aawaaz.web.dto.PhoneTicketResponse;

/**
 * Inbound-phone flow: identify a caller by their phone number and file a ticket from a spoken
 * request — the phone equivalent of the kiosk's face-login + voice-request, reusing the same
 * {@link IntentService} (category), translation, and {@link RequestService#create} as the kiosk so
 * a phone ticket is identical to a kiosk ticket on the manager dashboard.
 */
@Service
public class PhoneService {

    private static final String DEFAULT_CATEGORY = "other";

    private final UserRepository users;
    private final IntentService intent;
    private final RequestService requests;
    private final CategoryRepository categories;

    public PhoneService(UserRepository users, IntentService intent, RequestService requests,
            CategoryRepository categories) {
        this.users = users;
        this.intent = intent;
        this.requests = requests;
        this.categories = categories;
    }

    /**
     * Find the active worker whose phone matches {@code caller}. Matches on the <b>national
     * 10-digit number</b> (digits only, last 10) so the caller may be passed any of:
     * {@code +917003598989}, {@code 07003598989}, or a bare {@code 7003598989} — and spaces or
     * dashes are ignored too. The stored {@code countryCode + number} is reduced the same way, so
     * the comparison is country-code / prefix agnostic.
     */
    public Optional<User> identify(String caller) {
        String target = national(caller);
        if (target.length() != 10) {
            return Optional.empty(); // need a full 10-digit number to match confidently
        }
        for (User u : users.findByUserTypeAndActiveTrueOrderByNameAsc(UserType.WORKER)) {
            String stored = national(nullToEmpty(u.getPhoneCountryCode()) + nullToEmpty(u.getPhoneNumber()));
            if (stored.equals(target)) {
                return Optional.of(u);
            }
        }
        return Optional.empty();
    }

    /**
     * File a ticket from a phone call. Identifies the caller (404 if not a registered worker),
     * classifies the category via the LLM (default {@code other}), derives urgency, translates to
     * English inside {@link RequestService#create}, and returns the ticket number + category label.
     */
    public PhoneTicketResponse createTicket(String caller, String text, String language) {
        User worker = identify(caller).orElseThrow(() -> new ResponseStatusException(
                HttpStatus.NOT_FOUND, "Caller number is not a registered worker"));

        String lang = (language == null || language.isBlank()) ? worker.getLanguageCode() : language;

        IntentResponse classified = intent.classify(text, lang);
        String categoryKey = (classified.category() == null || classified.category().isBlank())
                ? DEFAULT_CATEGORY
                : classified.category();
        Urgency urgency = isHighUrgency(categoryKey) ? Urgency.HIGH : Urgency.NORMAL;

        Request created = requests.create(
                new CreateRequestRequest(worker.getId(), text, lang, categoryKey, urgency));

        String label = categories.findById(categoryKey).map(Category::getLabel).orElse(categoryKey);
        return new PhoneTicketResponse(created.getId(), label);
    }

    /**
     * The worker's number as {@code +91XXXXXXXXXX} (national 10-digit, prefixed with +91) for the
     * identify response / callbacks; null if no usable 10-digit number is on file.
     */
    public static String callerNumber(User worker) {
        String n = national(nullToEmpty(worker.getPhoneCountryCode())
                + nullToEmpty(worker.getPhoneNumber()));
        return n.length() == 10 ? "+91" + n : null;
    }

    /** Safety and health are high urgency — mirrors the kiosk's categoriser. */
    private static boolean isHighUrgency(String categoryKey) {
        return "safety".equals(categoryKey) || "health".equals(categoryKey);
    }

    private static String digits(String s) {
        return s == null ? "" : s.replaceAll("\\D", "");
    }

    /**
     * The national 10-digit number: strip to digits, then take the last 10 (dropping a {@code 91}
     * country code or a {@code 0} trunk prefix). Shorter input is returned as-is so it won't
     * accidentally match on a partial tail.
     */
    private static String national(String s) {
        String d = digits(s);
        return d.length() >= 10 ? d.substring(d.length() - 10) : d;
    }

    private static String nullToEmpty(String s) {
        return s == null ? "" : s;
    }
}
