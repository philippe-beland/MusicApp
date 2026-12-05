from typing import Optional
from uuid import UUID

from pydantic import BaseModel, Field


class InstrumentVariant(BaseModel):
    """
    Physical/technical implementation of an instrument.

    Examples:
      Guitar  → Acoustic, Electric, Classical, 7-string, 12-string
      Piano   → Grand, Upright, Digital, Prepared
      Bass    → 4-string, 5-string, Fretless
    """

    id: Optional[UUID] = Field(default=None)
    instrument_id: UUID
    name: str                       # 'Acoustic', 'Electric', '7-string', 'Grand' …
    aliases: list[str] = []

    def __str__(self) -> str:
        return self.name

    def to_db(self) -> dict:
        return {
            "id": str(self.id) if self.id else None,
            "instrument_id": str(self.instrument_id),
            "name": self.name,
            "aliases": self.aliases,
        }

    @classmethod
    def from_db(cls, record: dict) -> "InstrumentVariant":
        return cls(
            id=UUID(record["id"]) if record.get("id") else None,
            instrument_id=UUID(record["instrument_id"]),
            name=record["name"],
            aliases=record.get("aliases") or [],
        )
