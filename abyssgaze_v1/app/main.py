from __future__ import annotations

import os
from pathlib import Path
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from app.routers.focus import router as focus_router
from app.services.security import get_allowed_origins

ALLOWED_ORIGINS = get_allowed_origins()
MAX_HTTP_BODY_BYTES = int(os.getenv("ABYSSGAZE_MAX_BODY_BYTES", str(2 * 1024 * 1024)))


class _BodyTooLargeError(Exception):
    pass


class MaxBodySizeMiddleware:
    """Rejects oversized HTTP payloads before JSON/Pydantic parsing or SQLite work."""

    def __init__(self, app, max_bytes: int = MAX_HTTP_BODY_BYTES) -> None:
        self.app = app
        self.max_bytes = max_bytes

    async def __call__(self, scope, receive, send) -> None:
        if scope.get("type") != "http":
            await self.app(scope, receive, send)
            return

        for key, val in scope.get("headers", ()):
            if key.lower() == b"content-length":
                try:
                    if int(val.decode("ascii")) > self.max_bytes:
                        resp = JSONResponse({"detail": "請求內容過大"}, status_code=413)
                        await resp(scope, receive, send)
                        return
                except ValueError:
                    resp = JSONResponse({"detail": "無效的 Content-Length 標頭"}, status_code=400)
                    await resp(scope, receive, send)
                    return

        received_bytes = 0
        response_started = False

        async def limited_receive():
            nonlocal received_bytes
            message = await receive()
            if message.get("type") == "http.request":
                received_bytes += len(message.get("body", b""))
                if received_bytes > self.max_bytes:
                    raise _BodyTooLargeError()
            return message

        async def tracked_send(message):
            nonlocal response_started
            if message.get("type") == "http.response.start":
                response_started = True
            await send(message)

        try:
            await self.app(scope, limited_receive, tracked_send)
        except _BodyTooLargeError:
            if not response_started:
                resp = JSONResponse({"detail": "請求內容過大"}, status_code=413)
                await resp(scope, receive, send)


app = FastAPI(
    title="AbyssGaze 深淵凝視 v1.0 API",
    description="Panopticon 視線追蹤專注強制介入後端服務（支援 Android 主動攔截與 iOS Screen Time 護盾）",
    version="1.0.0",
)

# Restrict CORS to explicit allowlisted origins without ambient credentials
app.add_middleware(
    CORSMiddleware,
    allow_origins=ALLOWED_ORIGINS,
    allow_credentials=False,
    allow_methods=["GET", "POST", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type"],
)
app.add_middleware(MaxBodySizeMiddleware, max_bytes=MAX_HTTP_BODY_BYTES)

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
