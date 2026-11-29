# Combined Aawaaz image: Java backend + Python face server in one container.
# Built by docker-compose from the repo root.

# --- Stage 1: build the Spring Boot jar ---
FROM eclipse-temurin:17-jdk AS build
WORKDIR /build
COPY aawaaz-backend/ ./
RUN ./mvnw -q -B -DskipTests package

# --- Stage 2: runtime (Python base + JRE + face server + jar) ---
# Pin bookworm: it ships OpenJDK 17 (Debian 13/trixie does not).
FROM python:3.11-slim-bookworm
WORKDIR /app

# JRE (for the backend) + OpenCV runtime libs (for InsightFace).
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        openjdk-17-jre-headless libgl1 libglib2.0-0 \
    && rm -rf /var/lib/apt/lists/*

# Face server: deps + model (baked in) + code.
COPY aawaaz-face/requirements.txt /app/face/requirements.txt
RUN pip install --no-cache-dir -r /app/face/requirements.txt
COPY aawaaz-face/download_models.py /app/face/download_models.py
RUN python /app/face/download_models.py
COPY aawaaz-face/app.py /app/face/app.py

# Backend jar.
COPY --from=build /build/target/aawaaz-backend-*.jar /app/app.jar

# Run both.
COPY start.sh /app/start.sh
RUN chmod +x /app/start.sh

EXPOSE 8080
# SARVAM_API_KEY injected at runtime; the backend reaches the face server on localhost:8000.
CMD ["/app/start.sh"]
