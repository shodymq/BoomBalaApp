from pathlib import Path

from fastapi import Depends, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from .api.router import api_router
from .core.config.settings import get_settings
from .core.config.validation import (
    log_runtime_configuration,
    validate_runtime_configuration,
)
from .core.database.session import get_db_session
from .core.exceptions.handlers import register_exception_handlers
from .core.logging.setup import configure_logging
from .core.middleware.request_id import request_id_middleware



def fastapi_exposure_kwargs(settings) -> dict[str, str | None]:
    """F-07: interactive docs and the OpenAPI schema only for local work.

    Staging and production serve no /docs, /redoc or /openapi.json: the full
    admin/partner/payment surface is not published to the internet.
    """
    if settings.is_development or settings.is_test:
        return {'docs_url': '/docs', 'redoc_url': '/redoc', 'openapi_url': '/openapi.json'}
    return {'docs_url': None, 'redoc_url': None, 'openapi_url': None}


configure_logging()
settings = get_settings()
runtime_configuration = validate_runtime_configuration(settings)
log_runtime_configuration(runtime_configuration)

app = FastAPI(
    title=settings.app_name,
    version='0.1.0',
    **fastapi_exposure_kwargs(settings),
)
register_exception_handlers(app)
app.middleware('http')(request_id_middleware)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins_list,
    allow_credentials=True,
    allow_methods=['*'],
    allow_headers=['*'],
)

app.include_router(api_router, prefix='/api/v1')

if settings.storage_backend.lower() == 'local':
    media_root = Path(settings.media_root)
    media_root.mkdir(parents=True, exist_ok=True)
    app.mount(
        settings.normalized_media_url_prefix,
        StaticFiles(directory=media_root),
        name='media',
    )


@app.get('/healthz', tags=['health'])
def healthcheck(session: Session = Depends(get_db_session)) -> dict[str, str]:
    try:
        session.execute(text('SELECT 1'))
    except SQLAlchemyError as exc:
        raise HTTPException(
            status_code=503,
            detail='database_unavailable',
        ) from exc
    return {'status': 'ok'}
