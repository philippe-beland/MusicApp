from enum import StrEnum
from typing import TYPE_CHECKING, Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field

if TYPE_CHECKING:
    from src.core.models.music_elements.instrument import Instrument
    from src.core.models.music_elements.instrument_variant import InstrumentVariant


class Processing(StrEnum):
    CLEAN = "clean"
    DISTORTED = "distorted"
    OVERDRIVE = "overdrive"
    ACOUSTIC = "acoustic"
    MUTED = "muted"
    PALM_MUTE = "palm_mute"
    HARMONICS = "harmonics"
    OTHER = "other"


class SubPart(BaseModel):
    """
    Concrete track within a specific Piece — the grid row in the analysis.

    Groups under a Part (Work-level instrument group) via part_id.
    part_id may be None during parsing, before the corresponding Part has been
    found or created in the DB.
    """

    id: UUID = Field(default_factory=uuid4)

    part_id: Optional[UUID] = None   # resolved on DB persist
    piece_id: UUID

    name: Optional[str] = None
    tuning_id: Optional[UUID] = None
    processing: Optional[Processing] = None
    order_index: int = 0
    notes: Optional[str] = None

    musicxml_part_id: Optional[str] = None
    staff_count: int = 1
    instrument_variant_id: Optional[UUID] = None

    # Transient — carries the resolved Instrument during the parse→DB pipeline.
    # Not stored in sub_part; lives on the parent Part in the DB.
    instrument: Optional["Instrument"] = Field(default=None, exclude=True)
    # Transient — carries the matched variant hint during parsing.
    instrument_variant: Optional["InstrumentVariant"] = Field(default=None, exclude=True)

    def __repr__(self) -> str:
        return f"SubPart(id={self.id}, name={self.name!r}, piece_id={self.piece_id})"

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "part_id": str(self.part_id) if self.part_id else None,
            "piece_id": str(self.piece_id),
            "name": self.name,
            "tuning_id": str(self.tuning_id) if self.tuning_id else None,
            "processing": self.processing.value if self.processing else None,
            "order_index": self.order_index,
            "notes": self.notes,
            "musicxml_part_id": self.musicxml_part_id,
            "staff_count": self.staff_count,
            "instrument_variant_id": (
                str(self.instrument_variant_id) if self.instrument_variant_id else None
            ),
        }

    @classmethod
    def from_db(cls, record: dict) -> "SubPart":
        return cls(
            id=UUID(record["id"]),
            part_id=UUID(record["part_id"]) if record.get("part_id") else None,
            piece_id=UUID(record["piece_id"]),
            name=record.get("name"),
            tuning_id=UUID(record["tuning_id"]) if record.get("tuning_id") else None,
            processing=(
                Processing(record["processing"]) if record.get("processing") else None
            ),
            order_index=record.get("order_index", 0),
            notes=record.get("notes"),
            musicxml_part_id=record.get("musicxml_part_id"),
            staff_count=record.get("staff_count", 1),
            instrument_variant_id=(
                UUID(record["instrument_variant_id"])
                if record.get("instrument_variant_id")
                else None
            ),
        )
