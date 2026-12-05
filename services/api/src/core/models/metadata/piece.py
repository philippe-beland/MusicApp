import dataclasses
from typing import List, Optional
from uuid import UUID, uuid4

from music21.stream import Score
from pydantic import BaseModel, ConfigDict, Field

from src.core.models.metadata.credit import Credit
from src.core.models.metadata.file import File, FileMetadata
from src.core.models.metadata.genres import Genre
from src.core.models.metadata.work import Work
from src.core.models.structure.sub_part import SubPart
from src.core.models.structure.section import Section


class Piece(BaseModel):
    """
    Represents a musical piece, which can be a standalone work or part of a larger work (e.g., a movement in a symphony).
    """

    model_config = ConfigDict(arbitrary_types_allowed=True)

    id: UUID = Field(default_factory=uuid4)
    work: Optional[Work] = None
    mbid: Optional[str] = None
    spotify_id: Optional[str] = None
    qobuz_id: Optional[str] = None
    isrc: Optional[str] = None

    music21: Optional[Score] = Field(default=None, exclude=True)

    title: Optional[str] = None
    piece_number: Optional[int] = (
        None  # e.g. 1, 2, 3 for symphony movements; track number for albums
    )
    language: Optional[str] = None
    composer: Optional[str] = None
    lyricist: Optional[str] = Field(
        default=None, exclude=True
    )  # no SQL column — use contributors JSONB
    librettist: Optional[str] = None
    copyright: Optional[str] = None
    contributors: Optional[dict[str, List[str]]] = None

    # Musical properties
    key_signature: Optional[str] = None
    modal_flavor: Optional[str] = None
    time_signature: Optional[str] = None
    tempo_bpm: Optional[float] = None
    duration_ms: Optional[int] = None

    difficulty_level: Optional[str] = (
        None  # e.g., "beginner", "intermediate", "advanced"
    )
    feel: Optional[str] = None  # e.g., "swing", "straight", "shuffle"
    genre_id: Optional[UUID] = None
    genre: Optional[Genre] = Field(default=None, exclude=True)  # transient — loaded join
    form: Optional[str] = None  # e.g., "AABA", "verse-chorus", "sonata form"

    # Film music metadata
    scene_description: Optional[str] = (
        None  # for film music, describe the scene this piece is associated with
    )
    time_code: Optional[str] = (
        None  # for film music, the timecode in the film where this piece appears
    )

    # Progress flags
    listened: bool = False
    score_read: bool = False
    transcribed: bool = False
    analyzed: bool = False
    played: bool = False

    parts: List[SubPart] = Field(default_factory=list, exclude=True)
    sections: List[Section] = Field(default_factory=list, exclude=True)
    files: List[File] = Field(default_factory=list, exclude=True)
    credits: List[Credit] = Field(default_factory=list, exclude=True)

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "work_id": str(self.work.id) if self.work else None,
            "mbid": self.mbid,
            "spotify_id": self.spotify_id,
            "qobuz_id": self.qobuz_id,
            "isrc": self.isrc,
            "title": self.title,
            "piece_number": self.piece_number,
            "language": self.language,
            "composer": self.composer,
            "librettist": self.librettist,
            "copyright": self.copyright,
            "contributors": self.contributors,
            "key_signature": self.key_signature,
            "modal_flavor": self.modal_flavor,
            "time_signature": self.time_signature,
            "tempo_bpm": self.tempo_bpm,
            "duration_ms": self.duration_ms,
            "difficulty_level": self.difficulty_level,
            "feel": self.feel,
            "genre_id": str(self.genre_id) if self.genre_id else None,
            "form": self.form,
            "scene_description": self.scene_description,
            "time_code": self.time_code,
            "listened": self.listened,
            "score_read": self.score_read,
            "transcribed": self.transcribed,
            "analyzed": self.analyzed,
            "played": self.played,
        }

    @classmethod
    def from_db(
        cls,
        record: dict,
        work: Optional[Work] = None,
        parts: "List[SubPart] | None" = None,
        sections: "List[Section] | None" = None,
        files: "List[File] | None" = None,
    ) -> "Piece":
        return cls(
            id=UUID(record["id"]),
            work=work,
            mbid=record.get("mbid"),
            spotify_id=record.get("spotify_id"),
            qobuz_id=record.get("qobuz_id"),
            isrc=record.get("isrc"),
            title=record.get("title"),
            piece_number=record.get("piece_number"),
            language=record.get("language"),
            composer=record.get("composer"),
            librettist=record.get("librettist"),
            copyright=record.get("copyright"),
            contributors=record.get("contributors"),
            key_signature=record.get("key_signature"),
            modal_flavor=record.get("modal_flavor"),
            time_signature=record.get("time_signature"),
            tempo_bpm=record.get("tempo_bpm"),
            duration_ms=record.get("duration_ms"),
            difficulty_level=record.get("difficulty_level"),
            feel=record.get("feel"),
            genre_id=UUID(record["genre_id"]) if record.get("genre_id") else None,
            form=record.get("form"),
            scene_description=record.get("scene_description"),
            time_code=record.get("time_code"),
            listened=record.get("listened", False),
            score_read=record.get("score_read", False),
            transcribed=record.get("transcribed", False),
            analyzed=record.get("analyzed", False),
            played=record.get("played", False),
            parts=parts or [],
            sections=sections or [],
            files=files or [],
        )

    def get_metadata(self) -> FileMetadata:
        combined = {}
        for field in dataclasses.fields(FileMetadata):
            val = getattr(self, field.name, None)
            if val is not None:
                combined[field.name] = val

        return FileMetadata(**combined)

    def update_metadata(self, metadata: FileMetadata):
        for field in dataclasses.fields(FileMetadata):
            val = getattr(metadata, field.name, None)
            if val is None or not hasattr(self, field.name):
                continue
            setattr(self, field.name, val)
