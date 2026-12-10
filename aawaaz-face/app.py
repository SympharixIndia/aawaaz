"""Aawaaz face server — self-hosted face embedding (InsightFace / ONNX, CPU).

A tiny FastAPI service the Java backend calls (in the same container):

    POST /embed  { "imageBase64": "..." }  ->  { "embedding": [512 floats] }

Detects exactly one face and returns its L2-normalized ArcFace embedding, so the
backend can compare embeddings with a plain dot product (= cosine similarity).
Stateless — no storage; the backend owns enrolment and matching.
"""

import base64
import io
import os
from contextlib import asynccontextmanager

import cv2
import numpy as np
import onnxruntime as ort
from fastapi import FastAPI, HTTPException
from PIL import Image, ImageOps
from pydantic import BaseModel

# --- CPU-thread cap (this process only; does not touch the JVM backend) ---------------------
# InsightFace/ONNX on CPU default to one inference thread per host core. In the shared container
# that oversubscribes the CPU and thrashes against the Java backend, making face identify swing
# from ~2s to ~60s. Cap the threads so it stays fast AND consistent and leaves CPU for the backend.
# Tune with FACE_CPU_THREADS (start.sh also sets the matching OMP/BLAS env for this process).
_CPU_THREADS = max(1, int(os.environ.get("FACE_CPU_THREADS", "2")))
cv2.setNumThreads(_CPU_THREADS)

# ONNX Runtime's intra-op pool is sized to core count and is NOT governed by OMP_NUM_THREADS, and
# InsightFace doesn't expose SessionOptions — so cap it at session creation by augmenting
# InferenceSession.__init__ with capped SessionOptions. Defensive: on any issue it falls back to
# the original behaviour, so this can never break embedding.
_orig_session_init = ort.InferenceSession.__init__


def _capped_session_init(self, *args, **kwargs):
    if kwargs.get("sess_options") is None:
        try:
            so = ort.SessionOptions()
            so.intra_op_num_threads = _CPU_THREADS
            so.inter_op_num_threads = 1
            kwargs["sess_options"] = so
        except Exception:  # noqa: BLE001  — never let the cap break session creation
            pass
    _orig_session_init(self, *args, **kwargs)


ort.InferenceSession.__init__ = _capped_session_init

from insightface.app import FaceAnalysis  # noqa: E402  — must import after the ORT cap above

# Face-detector input size. 320 is plenty for a close-up kiosk face and ~4x cheaper than the
# 640 default, cutting per-identify CPU and latency. Tune with FACE_DET_SIZE.
_DET_SIZE = max(128, int(os.environ.get("FACE_DET_SIZE", "320")))

_state: dict = {}


@asynccontextmanager
async def lifespan(_app: FastAPI):
    fa = FaceAnalysis(name="buffalo_l", providers=["CPUExecutionProvider"])
    fa.prepare(ctx_id=-1, det_size=(_DET_SIZE, _DET_SIZE))  # ctx_id=-1 → CPU
    # Warm up once (first inference runs graph optimisation) so the first real identify isn't slow.
    try:
        fa.get(np.zeros((_DET_SIZE, _DET_SIZE, 3), dtype=np.uint8))
    except Exception:  # noqa: BLE001
        pass
    _state["fa"] = fa
    yield
    _state.clear()


app = FastAPI(title="Aawaaz Face", lifespan=lifespan)


class EmbedRequest(BaseModel):
    imageBase64: str


class EmbedResponse(BaseModel):
    embedding: list[float]


@app.get("/health")
def health():
    return {"status": "ok"}


@app.post("/embed", response_model=EmbedResponse)
def embed(req: EmbedRequest):
    try:
        raw = base64.b64decode(_strip_data_url(req.imageBase64))
        image = Image.open(io.BytesIO(raw))
        image = ImageOps.exif_transpose(image)  # apply camera rotation
        image = image.convert("RGB")
    except Exception as e:  # noqa: BLE001
        raise HTTPException(status_code=400, detail="Invalid image") from e

    # InsightFace expects a contiguous BGR array (like cv2.imread).
    bgr = cv2.cvtColor(np.array(image), cv2.COLOR_RGB2BGR)
    faces = _state["fa"].get(bgr)
    print(f"[embed] image={image.size} faces={len(faces)}", flush=True)
    if len(faces) == 0:
        raise HTTPException(status_code=422, detail="No face detected")
    if len(faces) > 1:
        raise HTTPException(status_code=422, detail="Multiple faces detected")

    embedding = faces[0].normed_embedding  # 512-d, L2-normalized
    return EmbedResponse(embedding=[float(x) for x in embedding])


def _strip_data_url(s: str) -> str:
    # Accept raw base64 or a data URL ("data:image/jpeg;base64,....").
    return s.split(",", 1)[1] if s.startswith("data:") else s
