package com.sympharix.aawaaz.web;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.stream.Collectors;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.http.HttpHeaders;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.sympharix.aawaaz.domain.Request;
import com.sympharix.aawaaz.domain.User;
import com.sympharix.aawaaz.repository.UserRepository;
import com.sympharix.aawaaz.service.ExcelExportService;
import com.sympharix.aawaaz.service.RequestService;
import com.sympharix.aawaaz.service.UserService;
import com.sympharix.aawaaz.web.dto.RequestResponse;
import com.sympharix.aawaaz.web.dto.UserResponse;

/** Manager data export. Streams an .xlsx workbook (Workers + Tickets) for HRMS / records. */
@RestController
@RequestMapping("/api/export")
public class ExportController {

    private static final String XLSX =
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";

    private final RequestService requestService;
    private final UserService userService;
    private final UserRepository users;
    private final ExcelExportService excel;

    public ExportController(RequestService requestService, UserService userService,
            UserRepository users, ExcelExportService excel) {
        this.requestService = requestService;
        this.userService = userService;
        this.users = users;
        this.excel = excel;
    }

    /**
     * Export tickets + the active-worker roster as an .xlsx download. With {@code from}+{@code to}
     * the Tickets sheet covers that date range (inclusive); without them it covers all tickets.
     */
    @GetMapping("/requests.xlsx")
    public ResponseEntity<byte[]> exportRequests(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate from,
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate to) {
        final List<Request> reqs;
        if (from != null || to != null) {
            RequestController.requireValidRange(from, to);
            reqs = requestService.listRange(from, to, null, null);
        } else {
            reqs = requestService.list(null, null, null);
        }

        List<Long> workerIds = reqs.stream().map(Request::getWorkerId).distinct().toList();
        Map<Long, User> byId = users.findAllById(workerIds).stream()
                .collect(Collectors.toMap(User::getId, u -> u));
        List<RequestResponse> tickets = reqs.stream()
                .map(r -> RequestResponse.from(r, byId.get(r.getWorkerId())))
                .toList();
        List<UserResponse> workers = userService.listWorkers().stream()
                .map(UserResponse::from)
                .toList();

        byte[] body = excel.build(tickets, workers);
        String filename = "aawaaz-export-" + LocalDate.now() + ".xlsx";
        return ResponseEntity.ok()
                .header(HttpHeaders.CONTENT_DISPOSITION, "attachment; filename=\"" + filename + "\"")
                .contentType(MediaType.parseMediaType(XLSX))
                .body(body);
    }
}
