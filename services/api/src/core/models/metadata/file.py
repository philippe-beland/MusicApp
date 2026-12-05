from dataclasses import dataclass, field
from enum import StrEnum
from typing import List, Optional
from uuid import UUID, uuid4

from music21.stream import Score
from pydantic import BaseModel, Field

from src.core.models.metadata.genres import Genre
from src.core.models.music_elements.instrument import Instrument
from src.core.models.structure.sub_part import SubPart
from src.core.models.structure.section import Section


class SourceType(StrEnum):
    MUSICXML = "musicxml"
    MUSESCORE = "musescore"
    GUITAR_PRO = "guitar_pro"
    MIDI = "midi"
    AUDIO = "audio"
    PDF_SCORE = "pdf_score"
    VIDEO = "video"
    ARTWORK = "artwork"


@dataclass
class FileMetadata:
    artist_name: str | None = None
    work_title: str | None = None
    work_number: str | None = None
    title: str | None = None
    piece_number: int | None = None
    instrument_name: str | None = None
    source_type: SourceType | None = None

    music21: Score | None = None
    composer: str | None = None
    lyricist: str | None = None
    librettist: str | None = None
    copyright: str | None = None

    mbid: Optional[str] = None
    spotify_id: Optional[str] = None
    qobuz_id: Optional[str] = None
    isrc: Optional[str] = None
    itunes_store_id: Optional[str] = None
    language: Optional[str] = None

    contributors: Optional[dict[str, List[str]]] = None

    key_signature: Optional[str] = None
    modal_flavor: Optional[str] = None
    time_signature: Optional[str] = None
    tempo_bpm: Optional[float] = None
    duration_ms: Optional[int] = None

    difficulty_level: Optional[str] = None
    feel: Optional[str] = None
    genre: Optional[Genre] = None
    form: Optional[str] = None

    scene_description: Optional[str] = None
    time_code: Optional[str] = None

    sections: List[Section] = field(default_factory=list)
    parts: List[SubPart] = field(default_factory=list)


class File(BaseModel):
    id: UUID = Field(default_factory=uuid4)
    piece_id: UUID
    source_type: SourceType
    instrument: Optional[Instrument] = None
    storage_url: Optional[str] = None
    is_primary: bool = False

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "piece_id": str(self.piece_id),
            "source_type": self.source_type.value,
            "instrument_id": (
                str(self.instrument.id) if self.instrument and self.instrument.id else None
            ),
            "storage_url": self.storage_url,
            "is_primary": self.is_primary,
        }

    @classmethod
    def from_db(cls, record: dict) -> "File":
        # PostgREST embeds the joined instrument as a nested dict when using
        # select("*, instrument(*)"); otherwise instrument stays None.
        instr_data = record.get("instrument")
        return cls(
            id=UUID(record["id"]),
            piece_id=UUID(record["piece_id"]),
            source_type=SourceType(record["source_type"]),
            instrument=Instrument.from_db(instr_data) if isinstance(instr_data, dict) else None,
            storage_url=record.get("storage_url"),
            is_primary=record.get("is_primary", False),
        )
