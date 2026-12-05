from typing import Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field

from src.core.models.music_elements.instrument import Instrument


class Part(BaseModel):
    """
    Instrument group at Work level — the global instrumentation of a Work.

    Shared across all Pieces in the Work. Holds no piece-specific data;
    piece-level details (tuning, processing, order, staff count) live on SubPart.
    """

    id: UUID = Field(default_factory=uuid4)
    work_id: UUID
    name: Optional[str] = None
    instrument_id: Optional[UUID] = None

    # Transient — populated when loaded with an instrument join; not stored.
    instrument: Optional[Instrument] = Field(default=None, exclude=True)

    def __repr__(self) -> str:
        return (
            f"Part(id={self.id}, name={self.name!r}, "
            f"instrument={self.instrument.name if self.instrument else None})"
        )

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "work_id": str(self.work_id),
            "name": self.name,
            "instrument_id": str(self.instrument_id) if self.instrument_id else None,
        }

    @classmethod
    def from_db(cls, record: dict) -> "Part":
        # PostgREST returns the joined instrument as a nested dict when using
        # select("*, instrument(*)"); otherwise instrument stays None.
        instr_data = record.get("instrument")
        instrument = Instrument.from_db(instr_data) if isinstance(instr_data, dict) else None
        return cls(
            id=UUID(record["id"]),
            work_id=UUID(record["work_id"]),
            name=record.get("name"),
            instrument_id=UUID(record["instrument_id"]) if record.get("instrument_id") else None,
            instrument=instrument,
        )
