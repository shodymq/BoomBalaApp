from re import fullmatch
from uuid import uuid4

from fastapi import Request
from starlette.responses import Response


REQUEST_ID_PATTERN = r'^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$'


def request_id_from_headers(request: Request) -> str:
    candidate = request.headers.get('x-request-id') or request.headers.get('x-correlation-id')
    if candidate and fullmatch(REQUEST_ID_PATTERN, candidate):
        return candidate
    return str(uuid4())


async def request_id_middleware(request: Request, call_next) -> Response:
    request_id = request_id_from_headers(request)
    request.state.request_id = request_id
    response = await call_next(request)
    response.headers['X-Request-ID'] = request_id
    return response
