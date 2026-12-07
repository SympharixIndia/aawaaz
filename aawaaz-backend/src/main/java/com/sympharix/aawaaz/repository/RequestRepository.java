package com.sympharix.aawaaz.repository;

import java.time.Instant;
import java.util.List;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Modifying;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.transaction.annotation.Transactional;

import com.sympharix.aawaaz.domain.Request;

public interface RequestRepository extends JpaRepository<Request, Long> {

    /** A worker's own requests, newest first (the app's "My requests"). */
    List<Request> findByWorkerIdOrderByCreatedAtDesc(Long workerId);

    /** Requests filed within [start, end) — a half-open day window for the daily listing. */
    List<Request> findByCreatedAtGreaterThanEqualAndCreatedAtLessThan(Instant start, Instant end);

    /**
     * Stamps a successful decision call without touching any other column — safe to run
     * from the async call thread (avoids a read-modify-write race with the manager's save).
     */
    @Modifying
    @Transactional
    @Query("update Request r set r.notifiedAt = :at, r.notifiedText = :text where r.id = :id")
    void markNotified(@Param("id") Long id, @Param("at") Instant at, @Param("text") String text);
}
