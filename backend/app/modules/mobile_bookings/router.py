from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from ...core.database.session import get_db_session
from ..mobile_auth.dependencies import get_current_mobile_user
from ..mobile_auth.schemas import MobileCurrentUserResponse
from .schemas import MobileBookingListResponse
from .service import MobileBookingService

router = APIRouter()


@router.get('/me/bookings', response_model=MobileBookingListResponse)
def list_mobile_bookings(
    current_mobile_user: MobileCurrentUserResponse = Depends(get_current_mobile_user),
    session: Session = Depends(get_db_session),
) -> MobileBookingListResponse:
    return MobileBookingService(session).list_for_mobile_user(current_mobile_user.id)
