package com.sympharix.aawaaz.repository;

import org.springframework.data.jpa.repository.JpaRepository;

import com.sympharix.aawaaz.domain.CallTemplate;

/** Intro templates for decision calls, keyed by language code (e.g. {@code hi-IN}). */
public interface CallTemplateRepository extends JpaRepository<CallTemplate, String> {
}
