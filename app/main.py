from fastapi import FastAPI
from mangum import Mangum

from app.core.codex_runtime import ensure_writable_codex_home
from app.core.config import configure_logging
from app.api.routes import codex

def create_app() -> FastAPI:
    configure_logging()

    app = FastAPI(
        title="Codex Issue Reproduction",
        version="0.1.0",
        description="Minimal Codex CLI test API"
    )
    
    app.include_router(codex.router, prefix="/api", tags=["codex"])

    return app

ensure_writable_codex_home()
app = create_app()

handler = Mangum(app, lifespan="off")
