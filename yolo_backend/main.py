"""SafePath AI - YOLO object detection API.

Run (use 0.0.0.0 so a physical phone on the same Wi-Fi can reach it):
    uvicorn main:app --host 0.0.0.0 --port 8000

Install:
    pip install fastapi "uvicorn[standard]" python-multipart pillow ultralytics

Optional environment variables:
    YOLO_MODEL     path to a model file (overrides the models/ folder search)
    DEFAULT_CONF   default confidence threshold   (default 0.35)
    DEFAULT_IMGSZ  default inference image size   (default 960)
"""

import io
import logging
import os
import threading
import time
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Dict, List, Optional

import torch
from fastapi import FastAPI, File, HTTPException, Query, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware
from PIL import Image, ImageOps, UnidentifiedImageError
from ultralytics import YOLO

logging.basicConfig(level=logging.INFO)
logger = logging.getLogger("safepath")

# ───────────────────────────── configuration ─────────────────────────────

BASE_DIR = Path(__file__).resolve().parent
MODEL_DIR = BASE_DIR / "models"

MAX_UPLOAD_BYTES = 10 * 1024 * 1024  # 10 MB
DEFAULT_CONF = float(os.getenv("DEFAULT_CONF", "0.35"))
DEFAULT_IMGSZ = int(os.getenv("DEFAULT_IMGSZ", "960"))
NMS_IOU = 0.5
MAX_DETECTIONS = 100

USE_CUDA = torch.cuda.is_available()
DEVICE = 0 if USE_CUDA else "cpu"  # GPU is much faster when available


def _find_model() -> Path:
    """Pick the YOLO model: env override first, then best available file."""
    candidates: List[Path] = []
    if os.getenv("YOLO_MODEL"):
        candidates.append(Path(os.environ["YOLO_MODEL"]))
    candidates += [
        MODEL_DIR / name
        for name in ("yolo11m.pt", "yolo11l.pt", "yolo11s.pt", "yolo11n.pt")
    ]
    found = next((p for p in candidates if p.exists()), None)
    if found is None:
        raise FileNotFoundError(
            f"No YOLO model found. Put yolo11m.pt (or yolo11n.pt) in {MODEL_DIR}"
        )
    return found


model_path = _find_model()
model = YOLO(str(model_path))

# class name (lowercase) -> class id, used by the optional `classes` filter
CLASS_IDS: Dict[str, int] = {
    str(name).lower(): int(cid) for cid, name in model.names.items()
}

# PyTorch inference is not safe to run from several threads at once.
_predict_lock = threading.Lock()


@asynccontextmanager
async def lifespan(app: FastAPI):
    # Warm up so the first real request is not slow.
    warmup = Image.new("RGB", (640, 480))
    with _predict_lock:
        model.predict(
            warmup, imgsz=DEFAULT_IMGSZ, device=DEVICE, half=USE_CUDA, verbose=False
        )
    logger.info(
        "Loaded %s on %s and warmed up.", model_path.name, "GPU" if USE_CUDA else "CPU"
    )
    yield


app = FastAPI(
    title="SafePath AI Object Detection API",
    description="YOLO object detection backend for the SafePath AI app",
    version="1.2",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
)

# ─────────────────────────────── helpers ────────────────────────────────


def _decode_image(contents: bytes) -> Image.Image:
    """Decode the upload and apply EXIF rotation so boxes match the camera view."""
    try:
        image = Image.open(io.BytesIO(contents))
        image = ImageOps.exif_transpose(image)
        return image.convert("RGB")
    except (UnidentifiedImageError, OSError):
        raise HTTPException(status_code=400, detail="Could not decode image.")


def _parse_classes(raw: Optional[str]) -> Optional[List[int]]:
    """'person,car,56' -> [0, 2, 56]. Returns None when no filter is given."""
    if not raw or not raw.strip():
        return None

    ids: List[int] = []
    for token in raw.split(","):
        token = token.strip().lower()
        if not token:
            continue
        if token.isdigit() and int(token) in model.names:
            ids.append(int(token))
        elif token in CLASS_IDS:
            ids.append(CLASS_IDS[token])
        else:
            raise HTTPException(status_code=400, detail=f"Unknown class: '{token}'.")
    return ids or None


def _extract_detections(result, width: int, height: int) -> List[dict]:
    """Convert YOLO output to plain dictionaries, highest confidence first."""
    if result is None or result.boxes is None or len(result.boxes) == 0:
        return []

    boxes = result.boxes
    xyxy = boxes.xyxy.cpu().numpy()
    confidences = boxes.conf.cpu().numpy()
    class_ids = boxes.cls.cpu().numpy().astype(int)
    image_area = float(width * height) or 1.0

    detections = []
    for (x1, y1, x2, y2), conf, class_id in zip(xyxy, confidences, class_ids):
        area = max(0.0, float(x2 - x1)) * max(0.0, float(y2 - y1))
        detections.append(
            {
                "label": result.names[int(class_id)],
                "confidence": round(float(conf), 4),
                "class_id": int(class_id),
                "box": [
                    round(float(x1), 2),
                    round(float(y1), 2),
                    round(float(x2), 2),
                    round(float(y2), 2),
                ],
                # share of the frame the object fills (rough closeness hint)
                "area_ratio": round(area / image_area, 4),
            }
        )

    detections.sort(key=lambda d: d["confidence"], reverse=True)
    return detections


def _process_image(
    contents: bytes,
    conf: float,
    imgsz: int,
    class_ids: Optional[List[int]],
    tta: bool,
) -> dict:
    """Decode and run YOLO. Runs in a worker thread, not on the event loop."""
    image = _decode_image(contents)
    width, height = image.size

    started = time.perf_counter()
    with _predict_lock:
        results = model.predict(
            source=image,
            conf=conf,
            imgsz=imgsz,
            iou=NMS_IOU,
            max_det=MAX_DETECTIONS,
            classes=class_ids,
            augment=tta,
            device=DEVICE,
            half=USE_CUDA,
            verbose=False,
        )
    inference_ms = round((time.perf_counter() - started) * 1000, 1)

    detections = _extract_detections(results[0] if results else None, width, height)

    return {
        "success": True,
        "model": model_path.stem,
        "image_width": width,  # boxes are in this coordinate space
        "image_height": height,
        "conf_used": conf,
        "imgsz_used": imgsz,
        "inference_ms": inference_ms,
        "total_objects": len(detections),
        "detections": detections,
    }


# ─────────────────────────────── endpoints ──────────────────────────────


@app.get("/")
def home():
    return {
        "message": "SafePath AI YOLO API is running",
        "model": model_path.stem,
        "status": "ready",
    }


@app.get("/health")
def health():
    return {
        "status": "healthy",
        "model_loaded": True,
        "model": model_path.name,
        "device": "cuda" if USE_CUDA else "cpu",
    }


@app.get("/classes")
def classes():
    """All object names the model can detect."""
    return {"count": len(model.names), "classes": list(model.names.values())}


@app.post("/detect")
async def detect_objects(
    file: UploadFile = File(...),
    conf: float = Query(DEFAULT_CONF, ge=0.05, le=0.95),
    imgsz: int = Query(DEFAULT_IMGSZ, ge=320, le=1280),
    classes: Optional[str] = Query(
        None, description="Only detect these classes, e.g. 'person,car,chair'"
    ),
    tta: bool = Query(False, description="Test-time augmentation: more accurate, slower"),
):
    # NOTE: the content type is NOT checked. Flutter's MultipartFile sends
    # 'application/octet-stream' unless told otherwise, and decoding below
    # already rejects anything that is not a real image.

    # YOLO works on multiples of 32, so round to the nearest one.
    imgsz = int(round(imgsz / 32) * 32)
    class_ids = _parse_classes(classes)

    contents = await file.read(MAX_UPLOAD_BYTES + 1)
    if not contents:
        raise HTTPException(status_code=400, detail="Uploaded image is empty.")
    if len(contents) > MAX_UPLOAD_BYTES:
        raise HTTPException(status_code=413, detail="Image is larger than 10 MB.")

    try:
        return await run_in_threadpool(
            _process_image, contents, conf, imgsz, class_ids, tta
        )
    except HTTPException:
        raise
    except Exception:
        logger.exception("Detection failed")
        raise HTTPException(status_code=500, detail="Detection failed on the server.")