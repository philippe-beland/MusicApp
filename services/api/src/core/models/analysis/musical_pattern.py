from enum import StrEnum
from typing import Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field


class PatternType(StrEnum):
    RIFF = "riff"
    MOTIF = "motif"
    LEITMOTIV = "leitmotiv"
    THEME = "theme"
    MELODY = "melody"
    ACCOMPANIMENT = "accompaniment"
    OSTINATO = "ostinato"
    BASS_LINE = "bass_line"
    HARMONIC_PROGRESSION = "harmonic_progression"
    RHYTHMIC_PATTERN = "rhythmic_pattern"
    OTHER = "other"


class MusicalPattern(BaseModel):
    """
    A canonical, abstract recurring pattern — cross-section, cross-piece, cross-artist.
    e.g. "Enter Sandman main riff", "Fate motif".

    Created automatically during analysis (with a generated name) and intended to be
    renamed / curated before DB persistence.
    """

    id: UUID = Field(default_factory=uuid4)
    name: str
    pattern_type: Optional[PatternType] = None
    description: Optional[str] = None
    first_appearance_notes: Optional[str] = None
    metadata: Optional[dict] = None

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "name": self.name,
            "pattern_type": self.pattern_type.value if self.pattern_type else None,
            "description": self.description,
            "first_appearance_notes": self.first_appearance_notes,
            "metadata": self.metadata,
        }

    @classmethod
    def from_db(cls, record: dict) -> "MusicalPattern":
        return cls(
            id=UUID(record["id"]),
            name=record["name"],
            pattern_type=(
                PatternType(record["pattern_type"]) if record.get("pattern_type") else None
            ),
            description=record.get("description"),
            first_appearance_notes=record.get("first_appearance_notes"),
            metadata=record.get("metadata"),
        )
