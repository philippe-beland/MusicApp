from datetime import datetime
from enum import StrEnum
from typing import List, Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field


class ArtistType(StrEnum):
    PERSON   = "person"
    ENSEMBLE = "ensemble"
    ALIAS    = "alias"


class Artist(BaseModel):
    id: UUID = Field(default_factory=uuid4)
    mbid: Optional[str] = None
    spotify_id: Optional[str] = None
    qobuz_id: Optional[str] = None

    name: str
    type: Optional[ArtistType] = None
    birth_date: Optional[datetime] = None
    death_date: Optional[datetime] = None
    country: Optional[str] = None
    members: Optional[List[str]] = None
    notes: Optional[str] = None

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "mbid": self.mbid,
            "spotify_id": self.spotify_id,
            "qobuz_id": self.qobuz_id,
            "name": self.name,
            "type": self.type.value if self.type else None,
            "birth_date": self.birth_date,
            "death_date": self.death_date,
            "country": self.country,
            "members": self.members,
            "notes": self.notes,
        }

    @classmethod
    def from_db(cls, record: dict) -> "Artist":
        return cls(
            id=UUID(record["id"]),
            mbid=record.get("mbid"),
            spotify_id=record.get("spotify_id"),
            qobuz_id=record.get("qobuz_id"),
            name=record["name"],
            type=ArtistType(record["type"]) if record.get("type") else None,
            birth_date=record.get("birth_date"),
            death_date=record.get("death_date"),
            country=record.get("country"),
            members=record.get("members"),
            notes=record.get("notes"),
        )
