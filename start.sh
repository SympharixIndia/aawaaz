#!/bin/sh
# Entrypoint for the combined Aawaaz container: runs the Python face server
# (internal, 127.0.0.1:8000) and the Java backend (public, 8080) together.
set -e

# Face server in the background; the backend calls it on localhost:8000.
#
# Thread caps are set ONLY on this line (prefix env applies to this command alone, NOT the JVM
# below): InsightFace/ONNX on CPU otherwise spawn ~one thread per host core and thrash against the
# JVM for the shared container CPU, making face identify swing wildly (2s..60s). Capping threads
# makes identify faster AND consistent, and leaves CPU for the backend. Tune via FACE_CPU_THREADS.
FACE_CPU_THREADS="${FACE_CPU_THREADS:-2}" \
FACE_DET_SIZE="${FACE_DET_SIZE:-320}" \
OMP_NUM_THREADS="${FACE_CPU_THREADS:-2}" \
OPENBLAS_NUM_THREADS="${FACE_CPU_THREADS:-2}" \
MKL_NUM_THREADS="${FACE_CPU_THREADS:-2}" \
NUMEXPR_NUM_THREADS="${FACE_CPU_THREADS:-2}" \
  uvicorn app:app --host 127.0.0.1 --port 8000 --app-dir /app/face &

# Backend in the foreground (keeps the container alive).
#
# Two JVM-level guards against the backend silently losing Sarvam after running a while
# (observed: every Sarvam call hangs to its read timeout → falls back to device STT/TTS and
# untranslated tickets; only a restart fixed it):
#
#  1. DNS TTL — the JVM caches hostname→IP lookups, and in this container it was pinning a
#     single api.sarvam.ai IP for far too long. Sarvam sits behind a rotating load balancer, so
#     when that IP is drained every new connection blackholes and hangs. Capping the DNS cache
#     makes the JVM re-resolve to a live IP within ~30s on its own — no restart needed (a restart
#     "fixing it" was just a forced re-resolution).
#  2. Keep-alive — recycle idle pooled connections well under the JDK's 20-minute default so a
#     connection that goes stale/half-open isn't reused.
exec java \
  -Dsun.net.inetaddr.ttl=30 \
  -Dsun.net.inetaddr.negative.ttl=0 \
  -Djdk.httpclient.keepalive.timeout=15 \
  -Djdk.httpclient.keepalive.timeout.h2=15 \
  -jar /app/app.jar
