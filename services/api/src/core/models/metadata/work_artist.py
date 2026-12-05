from enum import StrEnum
from typing import TYPE_CHECKING, Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field

if TYPE_CHECKING:
    from src.core.models.metadata.artist import Artist


class WorkArtistRole(StrEnum):
    COMPOSER  = "composer"
    LYRICIST  = "lyricist"
    ARRANGER  = "arranger"
    PERFORMER = "performer"
    CONDUCTOR = "conductor"
    FEATURED  = "featured"
    OTHER     = "other"


class WorkArtist(BaseModel):
    id: UUID = Field(default_factory=uuid4)
    work_id: UUID
    artist_id: UUID
    role: WorkArtistRole
    order_index: int = 0

    # Transient — populated via join when loading.
    artist: Optional["Artist"] = Field(default=None, exclude=True)

    def __str__(self) -> str:
        name = self.artist.name if self.artist else str(self.artist_id)
        return f"{name} ({self.role})"

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "work_id": str(self.work_id),
            "artist_id": str(self.artist_id),
            "role": self.role.value,
            "order_index": self.order_index,
        }

    @classmethod
    def from_db(cls, record: dict) -> "WorkArtist":
        from src.core.models.metadata.artist import Artist

        artist_data = record.get("artist")
        artist = Artist.from_db(artist_data) if isinstance(artist_data, dict) else None
        return cls(
            id=UUID(record["id"]),
            work_id=UUID(record["work_id"]),
            artist_id=UUID(record["artist_id"]),
            role=WorkArtistRole(record["role"]),
            order_index=record.get("order_index", 0),
            artist=artist,
        )
