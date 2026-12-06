package com.sympharix.aawaaz.web;

import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.sympharix.aawaaz.service.IntentService;
import com.sympharix.aawaaz.web.dto.IntentRequest;
import com.sympharix.aawaaz.web.dto.IntentResponse;

import jakarta.validation.Valid;

/** Classifies a worker's spoken utterance into an intent (raise a request vs check a status). */
@RestController
@RequestMapping("/api/intent")
public class IntentController {

    private final IntentService intentService;

    public IntentController(IntentService intentService) {
        this.intentService = intentService;
    }

    @PostMapping
    public IntentResponse classify(@Valid @RequestBody IntentRequest request) {
        return intentService.classify(request.text(), request.languageCode());
    }
}
