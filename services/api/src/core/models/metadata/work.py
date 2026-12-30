from datetime import datetime
from enum import StrEnum
from typing import List, Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field

from src.core.models.metadata.artist import Artist
from src.core.models.metadata.work_artist import WorkArtist, WorkArtistRole


class WorkType(StrEnum):
    """How a work behaves in the app (not what the music is; see WorkForm)."""
    ALBUM           = "album"
    MULTI_MOVEMENT  = "multi_movement"
    SINGLE_MOVEMENT = "single_movement"
    SOUNDTRACK      = "soundtrack"
    OPERA           = "opera"
    OTHER           = "other"


class WorkForm(StrEnum):
    """Musical form of a classical work (optional, independent of WorkType)."""
    SYMPHONY   = "symphony"
    CONCERTO   = "concerto"
    SONATA     = "sonata"
    SUITE      = "suite"
    CHAMBER    = "chamber"
    TONE_POEM  = "tone_poem"
    OVERTURE   = "overture"
    PRELUDE    = "prelude"
    ETUDE      = "etude"
    VARIATIONS = "variations"
    FUGUE      = "fugue"
    MASS       = "mass"
    SONG_CYCLE = "song_cycle"
    BALLET     = "ballet"
    OTHER      = "other"


class Work(BaseModel):
    # Identifiers
    id: UUID = Field(default_factory=uuid4)
    mbid: Optional[str] = None
    spotify_id: Optional[str] = None
    qobuz_id: Optional[str] = None

    # Metadata
    title: str
    work_type: Optional[WorkType] = None
    form: Optional[WorkForm] = None
    country: Optional[str] = None
    release_date: Optional[datetime] = None

    # Classical metadata
    opus: Optional[str] = None              # 'Op. 67', 'Op. 49'
    catalogue_number: Optional[str] = None  # 'BWV 1007', 'K. 550', 'D. 960'
    premiere_date: Optional[datetime] = None
    premiere_location: Optional[str] = None

    # Film / media metadata
    film_title: Optional[str] = None
    director: Optional[str] = None
    awards: Optional[List[str]] = None

    # Release metadata
    artwork_url: Optional[str] = None
    label: Optional[str] = None
    producer: Optional[str] = None
    recording_studio: Optional[str] = None
    notes: Optional[str] = None

    # Transient — loaded via work_artist join; not stored on work row.
    artists: List[WorkArtist] = Field(default_factory=list, exclude=True)

    @property
    def primary_composer(self) -> Optional[Artist]:
        """First composer in work_artist; falls back to first artist overall."""
        composers = [wa for wa in self.artists if wa.role == WorkArtistRole.COMPOSER]
        bucket = composers or self.artists
        return bucket[0].artist if bucket else None

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "mbid": self.mbid,
            "spotify_id": self.spotify_id,
            "qobuz_id": self.qobuz_id,
            "title": self.title,
            "work_type": self.work_type.value if self.work_type else None,
            "form": self.form.value if self.form else None,
            "country": self.country,
            "release_date": self.release_date,
            "opus": self.opus,
            "catalogue_number": self.catalogue_number,
            "premiere_date": self.premiere_date,
            "premiere_location": self.premiere_location,
            "film_title": self.film_title,
            "director": self.director,
            "awards": self.awards,
            "artwork_url": self.artwork_url,
            "label": self.label,
            "producer": self.producer,
            "recording_studio": self.recording_studio,
            "notes": self.notes,
        }

    @classmethod
    def from_db(cls, record: dict) -> "Work":
        return cls(
            id=UUID(record["id"]),
            mbid=record.get("mbid"),
            spotify_id=record.get("spotify_id"),
            qobuz_id=record.get("qobuz_id"),
            title=record["title"],
            work_type=WorkType(record["work_type"]) if record.get("work_type") else None,
            form=WorkForm(record["form"]) if record.get("form") else None,
            country=record.get("country"),
            release_date=record.get("release_date"),
            opus=record.get("opus"),
            catalogue_number=record.get("catalogue_number"),
            premiere_date=record.get("premiere_date"),
            premiere_location=record.get("premiere_location"),
            film_title=record.get("film_title"),
            director=record.get("director"),
            awards=record.get("awards"),
            artwork_url=record.get("artwork_url"),
            label=record.get("label"),
            producer=record.get("producer"),
            recording_studio=record.get("recording_studio"),
            notes=record.get("notes"),
        )
