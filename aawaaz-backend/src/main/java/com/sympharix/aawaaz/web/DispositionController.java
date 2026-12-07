package com.sympharix.aawaaz.web;

import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.sympharix.aawaaz.service.DispositionService;
import com.sympharix.aawaaz.web.dto.DispositionRequest;
import com.sympharix.aawaaz.web.dto.DispositionResponse;

import jakarta.validation.Valid;

/** Parses a manager's spoken disposition into {@code {status, comment}} for the reply sheet. */
@RestController
@RequestMapping("/api/disposition")
public class DispositionController {

    private final DispositionService dispositionService;

    public DispositionController(DispositionService dispositionService) {
        this.dispositionService = dispositionService;
    }

    @PostMapping
    public DispositionResponse parse(@Valid @RequestBody DispositionRequest request) {
        return dispositionService.parse(request.text());
    }
}
