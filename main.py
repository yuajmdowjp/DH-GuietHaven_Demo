from __future__ import annotations

from pathlib import Path
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from app.routers.focus import router as focus_router

app = FastAPI(
    title="AbyssGaze 深淵凝視 v1.0 API",
    description="Panopticon 視線追蹤專注強制介入後端服務（支援 Android 主動攔截與 iOS Screen Time 護盾）",
    version="1.0.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(focus_router)

FRONTEND_FILE = Path(__file__).resolve().parent.parent / "frontend" / "abyssgaze_prototype.html"


@app.get("/health")
def health() -> dict:
    return {"status": "healthy", "service": "abyssgaze", "version": "1.0.0"}


@app.get("/")
def serve_prototype():
    if FRONTEND_FILE.exists():
        return FileResponse(FRONTEND_FILE)
    return {"message": "AbyssGaze API is running. Visit /docs for Swagger UI."}
