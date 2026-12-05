from typing import Any, Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field


class Instrument(BaseModel):
    """
    Musical instrument, sourced from the `instrument` DB table.
    The DB is the source of truth — use the `instrument` and `instrument_family`
    tables (migration 004) to add or modify instruments.
    """

    id: Optional[UUID] = Field(default=None)
    name: str
    family: Optional[str] = None          # joined from instrument_family.name
    instrument_family_id: Optional[UUID] = None
    transposition: Optional[str] = None   # 'Bb', 'F', 'Eb' — None means concert pitch
    aliases: list[str] = []

    def __str__(self) -> str:
        return self.name

    def to_db(self) -> dict:
        return {
            "id": str(self.id) if self.id else None,
            "name": self.name,
            "instrument_family_id": (
                str(self.instrument_family_id) if self.instrument_family_id else None
            ),
            "transposition": self.transposition,
            "aliases": self.aliases,
        }

    @classmethod
    def from_db(cls, record: dict) -> "Instrument":
        # PostgREST embeds the joined table as a nested dict
        family_data = record.get("instrument_family")
        family_name = family_data["name"] if isinstance(family_data, dict) else None
        return cls(
            id=UUID(record["id"]) if record.get("id") else None,
            name=record["name"],
            instrument_family_id=(
                UUID(record["instrument_family_id"])
                if record.get("instrument_family_id")
                else None
            ),
            family=family_name,
            transposition=record.get("transposition"),
            aliases=record.get("aliases") or [],
        )

    def model_copy(self, *, update: Optional[dict[str, Any]] = None, **kwargs) -> "Instrument":
        return super().model_copy(update=update, **kwargs)
