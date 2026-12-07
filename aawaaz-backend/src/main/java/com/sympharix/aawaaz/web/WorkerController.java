package com.sympharix.aawaaz.web;

import java.util.List;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import com.sympharix.aawaaz.service.UserService;
import com.sympharix.aawaaz.web.dto.UserResponse;
import com.sympharix.aawaaz.web.dto.WorkerRegistrationRequest;
import com.sympharix.aawaaz.web.dto.WorkerUpdateRequest;

import jakarta.validation.Valid;

/** Worker registration and management (list / edit / deactivate). */
@RestController
@RequestMapping("/api/workers")
public class WorkerController {

    private final UserService userService;

    public WorkerController(UserService userService) {
        this.userService = userService;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public UserResponse register(@Valid @RequestBody WorkerRegistrationRequest request) {
        return UserResponse.from(userService.registerWorker(request));
    }

    /** All active workers, by name — the manager's worker list. */
    @GetMapping
    public List<UserResponse> list() {
        return userService.listWorkers().stream().map(UserResponse::from).toList();
    }

    /** Update a worker's details (partial). */
    @PatchMapping("/{id}")
    public UserResponse update(
            @PathVariable Long id, @Valid @RequestBody WorkerUpdateRequest request) {
        return UserResponse.from(userService.updateWorker(id, request));
    }

    /** Deactivate a worker (soft-delete: hidden + can't log in; history kept). */
    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void deactivate(@PathVariable Long id) {
        userService.deactivateWorker(id);
    }
}
