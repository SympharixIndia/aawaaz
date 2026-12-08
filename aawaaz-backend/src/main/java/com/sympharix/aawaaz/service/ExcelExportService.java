package com.sympharix.aawaaz.service;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.time.Instant;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.List;

import org.apache.poi.ss.usermodel.Cell;
import org.apache.poi.ss.usermodel.CellStyle;
import org.apache.poi.ss.usermodel.Font;
import org.apache.poi.ss.usermodel.Row;
import org.apache.poi.ss.usermodel.Sheet;
import org.apache.poi.ss.usermodel.Workbook;
import org.apache.poi.xssf.usermodel.XSSFWorkbook;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import com.sympharix.aawaaz.web.dto.RequestResponse;
import com.sympharix.aawaaz.web.dto.UserResponse;

/**
 * Builds the manager's Excel export: a two-sheet workbook (Workers + Tickets) tied together by
 * Employee ID (HRMS-friendly). Timestamps are rendered in the configured zone (IST by default).
 */
@Service
public class ExcelExportService {

    private final DateTimeFormatter stamp;

    public ExcelExportService(@Value("${app.timezone:Asia/Kolkata}") String timezone) {
        this.stamp = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm").withZone(ZoneId.of(timezone));
    }

    private static final String[] WORKER_COLS =
            {"Employee ID", "Name", "Phone", "Profession", "Language", "Active"};
    private static final String[] TICKET_COLS = {
            "Ticket #", "Employee ID", "Worker Name", "Category", "Urgency", "Status",
            "Request (original)", "Request (English)", "Manager reply", "Reply (worker language)",
            "Created At", "Updated At", "Commented At", "Worker notified"};

    public byte[] build(List<RequestResponse> tickets, List<UserResponse> workers) {
        try (Workbook wb = new XSSFWorkbook();
                ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            CellStyle header = headerStyle(wb);
            writeWorkers(wb, header, workers);
            writeTickets(wb, header, tickets);
            wb.write(out);
            return out.toByteArray();
        } catch (IOException e) {
            throw new UncheckedIOException("Failed to build Excel export", e);
        }
    }

    private void writeWorkers(Workbook wb, CellStyle header, List<UserResponse> workers) {
        Sheet sheet = wb.createSheet("Workers");
        writeHeader(sheet, header, WORKER_COLS);
        int r = 1;
        for (UserResponse w : workers) {
            Row row = sheet.createRow(r++);
            set(row, 0, w.employeeId());
            set(row, 1, w.name());
            set(row, 2, phone(w.phoneCountryCode(), w.phoneNumber()));
            set(row, 3, w.profession());
            set(row, 4, w.languageCode());
            set(row, 5, "Yes"); // listWorkers() returns active workers only
        }
        autoSize(sheet, WORKER_COLS.length);
    }

    private void writeTickets(Workbook wb, CellStyle header, List<RequestResponse> tickets) {
        Sheet sheet = wb.createSheet("Tickets");
        writeHeader(sheet, header, TICKET_COLS);
        int r = 1;
        for (RequestResponse t : tickets) {
            Row row = sheet.createRow(r++);
            set(row, 0, t.id() == null ? "" : String.valueOf(t.id()));
            set(row, 1, t.workerEmployeeId());
            set(row, 2, t.workerName());
            set(row, 3, t.categoryKey());
            set(row, 4, t.urgency() == null ? "" : t.urgency().name());
            set(row, 5, t.status() == null ? "" : t.status().name());
            set(row, 6, t.originalText());
            set(row, 7, t.translatedText());
            set(row, 8, t.managerComment());
            set(row, 9, t.managerCommentTranslated());
            set(row, 10, ist(t.createdAt()));
            set(row, 11, ist(t.updatedAt()));
            set(row, 12, ist(t.commentedAt()));
            set(row, 13, ist(t.notifiedAt()));
        }
        autoSize(sheet, TICKET_COLS.length);
    }

    private void writeHeader(Sheet sheet, CellStyle style, String[] cols) {
        Row row = sheet.createRow(0);
        for (int i = 0; i < cols.length; i++) {
            Cell cell = row.createCell(i);
            cell.setCellValue(cols[i]);
            cell.setCellStyle(style);
        }
        sheet.createFreezePane(0, 1); // keep the header visible while scrolling
    }

    private static CellStyle headerStyle(Workbook wb) {
        CellStyle style = wb.createCellStyle();
        Font font = wb.createFont();
        font.setBold(true);
        style.setFont(font);
        return style;
    }

    private static void set(Row row, int col, String value) {
        row.createCell(col).setCellValue(value == null ? "" : value);
    }

    private String ist(Instant t) {
        return t == null ? "" : stamp.format(t);
    }

    private static String phone(String cc, String number) {
        if (number == null || number.isBlank()) {
            return "";
        }
        return ((cc == null ? "" : cc) + " " + number).trim();
    }

    private static void autoSize(Sheet sheet, int cols) {
        for (int i = 0; i < cols; i++) {
            sheet.autoSizeColumn(i);
        }
    }
}
