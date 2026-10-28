from typing import Literal

from pydantic import Field

from ..leads.schemas import BirthdayLeadCreate


class WhatsAppBirthdayLeadCreate(BirthdayLeadCreate):
    """WhatsApp intake cannot impersonate a website or mobile source."""

    source: Literal['whatsapp'] = 'whatsapp'
    conversationId: str = Field(min_length=1, max_length=128)
