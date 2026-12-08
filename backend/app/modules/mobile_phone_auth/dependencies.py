from functools import lru_cache

from fastapi import Depends
from sqlalchemy.orm import Session

from ...core.config.settings import Settings, get_settings
from ...core.database.session import get_db_session
from ...core.rate_limit.service import RateLimitService, get_rate_limit_service
from ..mobile_auth.dependencies import get_mobile_auth_service
from ..mobile_auth.service import MobileAuthService
from .otp_store import MemoryOtpStore, OtpStore, RedisOtpStore
from .service import PhoneAuthService
from .whatsapp_sender import WhatsAppOtpSender


@lru_cache
def _memory_store() -> MemoryOtpStore:
    return MemoryOtpStore()


@lru_cache
def _redis_store(url: str, prefix: str) -> RedisOtpStore:
    return RedisOtpStore(url, prefix)


def get_otp_store(settings: Settings = Depends(get_settings)) -> OtpStore:
    if settings.redis_url:
        return _redis_store(settings.redis_url, settings.redis_key_prefix)
    if settings.is_development or settings.is_test:
        return _memory_store()
    raise RuntimeError('REDIS_URL is required for WhatsApp OTP outside development and test')


def get_phone_auth_service(
    session: Session = Depends(get_db_session),
    settings: Settings = Depends(get_settings),
    auth_service: MobileAuthService = Depends(get_mobile_auth_service),
    rate_limits: RateLimitService = Depends(get_rate_limit_service),
) -> PhoneAuthService:
    # The store is only constructed when the feature is on, so a disabled
    # deployment never needs Redis for it.
    store = get_otp_store(settings) if settings.whatsapp_otp_enabled else _memory_store()
    return PhoneAuthService(
        session=session,
        settings=settings,
        store=store,
        sender=WhatsAppOtpSender(settings),
        rate_limits=rate_limits,
        auth_service=auth_service,
    )
