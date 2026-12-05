from typing import TYPE_CHECKING, Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field

if TYPE_CHECKING:
    from src.core.models.metadata.artist import Artist
    from src.core.models.music_elements.instrument import Instrument


class Credit(BaseModel):
    """
    One credited contribution to a Piece.

    role is free text — 'lead guitar', 'producer', 'conductor', 'piano', etc.
    artist_id is optional: use `name` for people without a DB artist entry.
    instrument_id links to a specific instrument when the role is a playing role.
    """

    id: UUID = Field(default_factory=uuid4)
    piece_id: UUID
    artist_id: Optional[UUID] = None
    name: Optional[str] = None       # free text when no artist entry exists
    role: str
    instrument_id: Optional[UUID] = None
    order_index: int = 0

    # Transient — populated via join.
    artist: Optional["Artist"] = Field(default=None, exclude=True)
    instrument: Optional["Instrument"] = Field(default=None, exclude=True)

    def __str__(self) -> str:
        who = (self.artist.name if self.artist else None) or self.name or "?"
        return f"{who} — {self.role}"

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "piece_id": str(self.piece_id),
            "artist_id": str(self.artist_id) if self.artist_id else None,
            "name": self.name,
            "role": self.role,
            "instrument_id": str(self.instrument_id) if self.instrument_id else None,
            "order_index": self.order_index,
        }

    @classmethod
    def from_db(cls, record: dict) -> "Credit":
        from src.core.models.metadata.artist import Artist
        from src.core.models.music_elements.instrument import Instrument

        artist_data = record.get("artist")
        artist = Artist.from_db(artist_data) if isinstance(artist_data, dict) else None

        instr_data = record.get("instrument")
        instrument = Instrument.from_db(instr_data) if isinstance(instr_data, dict) else None

        return cls(
            id=UUID(record["id"]),
            piece_id=UUID(record["piece_id"]),
            artist_id=UUID(record["artist_id"]) if record.get("artist_id") else None,
            name=record.get("name"),
            role=record["role"],
            instrument_id=UUID(record["instrument_id"]) if record.get("instrument_id") else None,
            order_index=record.get("order_index", 0),
            artist=artist,
            instrument=instrument,
        )
