#!/bin/sh
# Entrypoint for the combined Aawaaz container: runs the Python face server
# (internal, 127.0.0.1:8000) and the Java backend (public, 8080) together.
set -e

# Face server in the background; the backend calls it on localhost:8000.
uvicorn app:app --host 127.0.0.1 --port 8000 --app-dir /app/face &

# Backend in the foreground (keeps the container alive).
exec java -jar /app/app.jar
