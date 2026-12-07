package com.sympharix.aawaaz.service;

import java.util.List;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.web.server.ResponseStatusException;

import com.sympharix.aawaaz.domain.User;
import com.sympharix.aawaaz.domain.UserType;
import com.sympharix.aawaaz.repository.UserRepository;
import com.sympharix.aawaaz.web.dto.WorkerRegistrationRequest;
import com.sympharix.aawaaz.web.dto.WorkerUpdateRequest;

/** Registration and login (password + face) for workers and managers. */
@Service
public class UserService {

    private static final Logger log = LoggerFactory.getLogger(UserService.class);

    private final UserRepository users;
    private final PasswordEncoder passwordEncoder;
    private final FaceService faceService;
    private final double faceThreshold;

    public UserService(UserRepository users, PasswordEncoder passwordEncoder,
            FaceService faceService,
            @Value("${face.match-threshold:0.40}") double faceThreshold) {
        this.users = users;
        this.passwordEncoder = passwordEncoder;
        this.faceService = faceService;
        this.faceThreshold = faceThreshold;
    }

    /** Registers a new worker. 409 if the username is taken. Enrols a face if a photo is given. */
    public User registerWorker(WorkerRegistrationRequest req) {
        if (users.existsByUsernameIgnoreCase(req.username().trim())) {
            throw new ResponseStatusException(HttpStatus.CONFLICT, "Username already exists");
        }
        User worker = new User();
        worker.setUsername(req.username().trim());
        worker.setName(req.name().trim());
        worker.setPasswordHash(passwordEncoder.encode(req.password()));
        worker.setUserType(UserType.WORKER);
        worker.setProfession(req.profession() == null ? null : req.profession().trim());
        worker.setLanguageCode(req.languageCode());
        worker.setPhoneCountryCode(req.phoneCountryCode().trim());
        worker.setPhoneNumber(req.phoneNumber().trim());

        if (req.photoBase64() != null && !req.photoBase64().isBlank()) {
            worker.setFaceEmbedding(FaceService.toCsv(enrolFace(req.photoBase64())));
        }
        // Save first so IDENTITY assigns the id, then derive the Employee ID from it.
        User saved = users.save(worker);
        saved.setEmployeeId(String.format("EMP%04d", saved.getId()));
        return users.save(saved);
    }

    /** Active workers for the manager's worker list, by name. */
    public List<User> listWorkers() {
        return users.findByUserTypeAndActiveTrueOrderByNameAsc(UserType.WORKER);
    }

    /**
     * Partial update of a worker's details. 404 if absent, 400 if the id is a manager, 409 on a
     * username clash. Re-hashes a new PIN and re-enrols a new face photo when those are provided;
     * blank/absent fields are left unchanged.
     */
    public User updateWorker(Long id, WorkerUpdateRequest req) {
        User worker = requireWorker(id);
        if (req.username() != null && !req.username().isBlank()) {
            String uname = req.username().trim();
            if (!uname.equalsIgnoreCase(worker.getUsername())
                    && users.existsByUsernameIgnoreCase(uname)) {
                throw new ResponseStatusException(HttpStatus.CONFLICT, "Username already exists");
            }
            worker.setUsername(uname);
        }
        if (req.name() != null && !req.name().isBlank()) {
            worker.setName(req.name().trim());
        }
        if (req.profession() != null) {
            worker.setProfession(req.profession().isBlank() ? null : req.profession().trim());
        }
        if (req.languageCode() != null && !req.languageCode().isBlank()) {
            worker.setLanguageCode(req.languageCode());
        }
        if (req.phoneCountryCode() != null && !req.phoneCountryCode().isBlank()) {
            worker.setPhoneCountryCode(req.phoneCountryCode().trim());
        }
        if (req.phoneNumber() != null && !req.phoneNumber().isBlank()) {
            worker.setPhoneNumber(req.phoneNumber().trim());
        }
        if (req.password() != null && !req.password().isBlank()) {
            if (req.password().trim().length() < 4) {
                throw new ResponseStatusException(
                        HttpStatus.BAD_REQUEST, "PIN must be at least 4 digits");
            }
            worker.setPasswordHash(passwordEncoder.encode(req.password().trim()));
        }
        if (req.photoBase64() != null && !req.photoBase64().isBlank()) {
            double[] embedding = enrolFace(req.photoBase64());
            if (embedding.length > 0) { // don't wipe a good face if the server is merely down
                worker.setFaceEmbedding(FaceService.toCsv(embedding));
            }
        }
        return users.save(worker);
    }

    /** Soft-delete: deactivates a worker (hidden + can't log in; request history is kept). */
    public User deactivateWorker(Long id) {
        User worker = requireWorker(id);
        worker.setActive(false);
        return users.save(worker);
    }

    /** Loads a worker by id — 404 if absent, 400 if the id belongs to a manager. */
    private User requireWorker(Long id) {
        User user = users.findById(id).orElseThrow(
                () -> new ResponseStatusException(HttpStatus.NOT_FOUND, "Worker not found"));
        if (user.getUserType() != UserType.WORKER) {
            throw new ResponseStatusException(HttpStatus.BAD_REQUEST, "Not a worker");
        }
        return user;
    }

    /**
     * Embeds a registration photo. A bad photo (no/multiple faces → 400) is surfaced so the
     * worker retakes it; if the face server is merely unreachable, registration still proceeds
     * without a face (PIN-only) rather than failing.
     */
    private double[] enrolFace(String photoBase64) {
        try {
            return faceService.embed(photoBase64);
        } catch (ResponseStatusException e) {
            if (e.getStatusCode() == HttpStatus.BAD_REQUEST) {
                throw e; // bad photo → client retakes
            }
            log.warn("Face enrolment skipped (service unavailable): {}", e.getReason());
            return new double[0];
        }
    }

    /** Validates credentials; returns the user (manager or worker) or 401. */
    public User authenticate(String username, String rawPassword) {
        return users.findByUsernameIgnoreCase(username.trim())
                .filter(User::isActive)
                .filter(u -> passwordEncoder.matches(rawPassword, u.getPasswordHash()))
                .orElseThrow(() -> new ResponseStatusException(
                        HttpStatus.UNAUTHORIZED, "Invalid username or password"));
    }

    /** Identifies a worker by face (1:N). 400 bad photo / 503 service down / 401 no match. */
    public User authenticateByFace(String photoBase64) {
        double[] probe = faceService.embed(photoBase64);

        User best = null;
        double bestSim = -1;
        for (User u : users.findAll()) {
            if (!u.isActive()
                    || u.getFaceEmbedding() == null || u.getFaceEmbedding().isBlank()) {
                continue;
            }
            double sim = FaceService.similarity(probe, FaceService.fromCsv(u.getFaceEmbedding()));
            if (sim > bestSim) {
                bestSim = sim;
                best = u;
            }
        }
        if (best != null && bestSim >= faceThreshold) {
            return best;
        }
        throw new ResponseStatusException(HttpStatus.UNAUTHORIZED, "Face not recognised");
    }
}
