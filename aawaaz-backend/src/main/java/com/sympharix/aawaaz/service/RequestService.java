package com.sympharix.aawaaz.service;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.stream.Collectors;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import com.sympharix.aawaaz.domain.Category;
import com.sympharix.aawaaz.domain.Request;
import com.sympharix.aawaaz.domain.RequestStatus;
import com.sympharix.aawaaz.domain.User;
import com.sympharix.aawaaz.domain.UserType;
import com.sympharix.aawaaz.repository.CategoryRepository;
import com.sympharix.aawaaz.repository.RequestRepository;
import com.sympharix.aawaaz.repository.UserRepository;
import com.sympharix.aawaaz.web.dto.CreateRequestRequest;
import com.sympharix.aawaaz.web.dto.UpdateRequestRequest;

@Service
public class RequestService {

    private final RequestRepository requests;
    private final UserRepository users;
    private final CategoryRepository categories;
    private final TranslationService translation;
    private final ReplyTranslationService replyTranslation;
    private final CallService calls;
    /** Timezone used to group the dashboard's requests by day (the container runs in UTC;
     *  without this a ticket raised in the early IST hours lands on the previous day). */
    private final ZoneId zone;

    public RequestService(RequestRepository requests, UserRepository users,
            CategoryRepository categories, TranslationService translation,
            ReplyTranslationService replyTranslation, CallService calls,
            @Value("${app.timezone:Asia/Kolkata}") String timezone) {
        this.requests = requests;
        this.users = users;
        this.categories = categories;
        this.translation = translation;
        this.replyTranslation = replyTranslation;
        this.calls = calls;
        this.zone = ZoneId.of(timezone);
    }

    private static final String ENGLISH = "en-IN";

    /** Files a request: stores it verbatim and a canonical English translation (§3.1). */
    public Request create(CreateRequestRequest req) {
        if (!users.existsById(req.workerId())) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Worker not found");
        }
        if (!categories.existsById(req.categoryKey())) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Unknown category");
        }

        Request r = new Request();
        r.setWorkerId(req.workerId());
        r.setOriginalText(req.originalText());
        r.setOriginalLanguage(req.originalLanguage());
        r.setCategoryKey(req.categoryKey());
        r.setUrgency(req.urgency());
        r.setStatus(RequestStatus.OPEN);

        // Always translate to English (canonical) — the manager dashboard shows this.
        r.setTranslatedLanguage(ENGLISH);
        r.setTranslatedText(
                translation.translate(req.originalText(), req.originalLanguage(), ENGLISH));

        return requests.save(r);
    }

    /** A worker's own requests, newest first. */
    public List<Request> forWorker(Long workerId) {
        return requests.findByWorkerIdOrderByCreatedAtDesc(workerId);
    }

    /** One request by its id (= ticket number). 404 if absent. */
    public Request get(Long id) {
        return requests.findById(id).orElseThrow(
                () -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Request not found"));
    }

    /**
     * Manager listing: optionally filtered by day/status/category, sorted by category
     * priority (safety/health first) then newest first.
     */
    public List<Request> list(LocalDate date, RequestStatus status, String categoryKey) {
        List<Request> base;
        if (date != null) {
            Instant start = date.atStartOfDay(zone).toInstant();
            Instant end = date.plusDays(1).atStartOfDay(zone).toInstant();
            base = requests.findByCreatedAtGreaterThanEqualAndCreatedAtLessThan(start, end);
        } else {
            base = requests.findAll();
        }
        return filterAndSort(base, status, categoryKey);
    }

    /**
     * Manager listing for a date range: every ticket created between {@code from} 00:00 and
     * (to + 1 day) 00:00 in the configured zone (inclusive of both days), filtered/sorted like
     * {@link #list}. Used by the date-range report and the Excel export.
     */
    public List<Request> listRange(LocalDate from, LocalDate to, RequestStatus status,
            String categoryKey) {
        Instant start = from.atStartOfDay(zone).toInstant();
        Instant end = to.plusDays(1).atStartOfDay(zone).toInstant();
        List<Request> base =
                requests.findByCreatedAtGreaterThanEqualAndCreatedAtLessThan(start, end);
        return filterAndSort(base, status, categoryKey);
    }

    /** Shared filter (status/category) + sort (category priority, then newest first). */
    private List<Request> filterAndSort(List<Request> base, RequestStatus status,
            String categoryKey) {
        Map<String, Integer> priority = categories.findAll().stream()
                .collect(Collectors.toMap(Category::getCategoryKey, Category::getPriority));

        return base.stream()
                .filter(r -> status == null || r.getStatus() == status)
                .filter(r -> categoryKey == null || categoryKey.equals(r.getCategoryKey()))
                .sorted(Comparator
                        .comparingInt((Request r) -> priority.getOrDefault(r.getCategoryKey(), 0))
                        .reversed()
                        .thenComparing(Request::getCreatedAt, Comparator.reverseOrder()))
                .toList();
    }

    /** Manager update: status and/or comment. 404 if the request doesn't exist. */
    public Request update(Long id, UpdateRequestRequest req) {
        Request r = requests.findById(id).orElseThrow(
                () -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Request not found"));

        if (req.status() != null) {
            r.setStatus(req.status());
        }
        if (req.managerComment() != null) {
            String managerLang = Optional.ofNullable(req.managerCommentLanguage())
                    .orElseGet(this::managerLanguage);
            r.setManagerComment(req.managerComment());
            r.setManagerCommentLanguage(managerLang);

            // Translate the reply into the worker's language for playback (§3.2).
            String workerLang = users.findById(r.getWorkerId())
                    .map(User::getLanguageCode)
                    .orElse(managerLang);
            r.setManagerCommentTranslatedLanguage(workerLang);
            // Domain-aware translation (LLM) so "leave" = holiday, not foliage; plain
            // translate is the fallback inside replyTranslation.
            r.setManagerCommentTranslated(
                    replyTranslation.translate(req.managerComment(), managerLang, workerLang));

            r.setCommentedAt(Instant.now());
        }
        r.setUpdatedAt(Instant.now());
        Request saved = requests.save(r);
        maybeNotify(req, saved);
        return saved;
    }

    /**
     * When the manager saved a non-empty reply (the decision), place a voice call to the
     * worker — unless we already called with this same decision (dedup). The call is async
     * and a no-op when the dialer isn't configured.
     */
    private void maybeNotify(UpdateRequestRequest req, Request saved) {
        if (req.managerComment() == null || req.managerComment().isBlank()) {
            return;
        }
        String decision = (saved.getManagerCommentTranslated() != null
                && !saved.getManagerCommentTranslated().isBlank())
                        ? saved.getManagerCommentTranslated()
                        : saved.getManagerComment();
        if (decision == null || decision.isBlank() || decision.equals(saved.getNotifiedText())) {
            return;
        }
        users.findById(saved.getWorkerId())
                .ifPresent(worker -> calls.notifyDecision(worker, saved.getId(), decision));
    }

    private String managerLanguage() {
        return users.findFirstByUserType(UserType.MANAGER)
                .map(User::getLanguageCode).orElse("en-IN");
    }
}
