#!/bin/sh
# Entrypoint for the combined Aawaaz container: runs the Python face server
# (internal, 127.0.0.1:8000) and the Java backend (public, 8080) together.
set -e

# Face server in the background; the backend calls it on localhost:8000.
uvicorn app:app --host 127.0.0.1 --port 8000 --app-dir /app/face &

# Backend in the foreground (keeps the container alive).
# Keep pooled outbound HTTP connections (to Sarvam) short-lived: some network hop between
# here and api.sarvam.ai silently drops idle connections well under the JDK's 20-minute
# default, so a long-lived connection goes stale and the next call fails over to the
# on-device fallback. Recycling connections before that happens avoids it.
exec java \
  -Djdk.httpclient.keepalive.timeout=60 \
  -Djdk.httpclient.keepalive.timeout.h2=60 \
  -jar /app/app.jar
