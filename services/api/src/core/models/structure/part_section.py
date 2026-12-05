from enum import StrEnum
from typing import Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field


class Role(StrEnum):
    MELODY = "melody"
    HARMONY = "harmony"
    BASS = "bass"
    RHYTHM = "rhythm"
    COUNTERMELODY = "countermelody"
    TEXTURE = "texture"
    SILENCE = "silence"
    OTHER = "other"


class TransformationType(StrEnum):
    TRANSPOSITION = "transposition"
    INVERSION = "inversion"
    RETROGRADE = "retrograde"
    AUGMENTATION = "augmentation"
    DIMINUTION = "diminution"
    VARIATION = "variation"
    FRAGMENTATION = "fragmentation"
    DEVELOPMENT = "development"


class NarrativeFunction(StrEnum):
    ESTABLISHMENT = "establishment"
    INTENSIFICATION = "intensification"
    CLIMAX = "climax"
    DISSOLUTION = "dissolution"
    TRANSITION = "transition"
    QUESTION = "question"
    ANSWER = "answer"


class PartSection(BaseModel):
    """
    What one instrument (part) plays in one section (or a sub-range of it).

    A section with N instruments has up to N PartSections.
    Multiple PartSections per instrument per section are allowed
    (e.g. silence then melody = 2 PartSections for the same instrument).

    `sub_part_id` is required for DB persistence but may be None during in-memory
    analysis (before sub_parts are saved to the database).
    """

    id: UUID = Field(default_factory=uuid4)
    section_id: UUID
    sub_part_id: Optional[UUID] = None
    analysis_layer_id: Optional[UUID] = None

    pattern_id: Optional[UUID] = None

    start_measure: Optional[int] = None
    end_measure: Optional[int] = None
    start_beat: Optional[float] = None
    end_beat: Optional[float] = None
    start_time_ms: Optional[int] = None
    end_time_ms: Optional[int] = None

    role: Optional[Role] = None

    # null transformation_type = this IS the canonical form of the pattern
    transformation_type: Optional[TransformationType] = None
    transformation_detail: Optional[dict] = None

    is_canonical: bool = False
    narrative_function: Optional[NarrativeFunction] = None
    confidence: float = 1.0
    notes: Optional[str] = None
    metadata: Optional[dict] = None

    # In-memory display only — not persisted to DB
    part_name: Optional[str] = Field(default=None, exclude=True)

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "section_id": str(self.section_id),
            "sub_part_id": str(self.sub_part_id) if self.sub_part_id else None,
            "analysis_layer_id": str(self.analysis_layer_id) if self.analysis_layer_id else None,
            "pattern_id": str(self.pattern_id) if self.pattern_id else None,
            "start_measure": self.start_measure,
            "end_measure": self.end_measure,
            "start_beat": self.start_beat,
            "end_beat": self.end_beat,
            "start_time_ms": self.start_time_ms,
            "end_time_ms": self.end_time_ms,
            "role": self.role.value if self.role else None,
            "transformation_type": (
                self.transformation_type.value if self.transformation_type else None
            ),
            "transformation_detail": self.transformation_detail,
            "is_canonical": self.is_canonical,
            "narrative_function": (
                self.narrative_function.value if self.narrative_function else None
            ),
            "confidence": self.confidence,
            "notes": self.notes,
            "metadata": self.metadata,
        }

    @classmethod
    def from_db(cls, record: dict) -> "PartSection":
        return cls(
            id=UUID(record["id"]),
            section_id=UUID(record["section_id"]),
            sub_part_id=UUID(record["sub_part_id"]) if record.get("sub_part_id") else None,
            analysis_layer_id=(
                UUID(record["analysis_layer_id"]) if record.get("analysis_layer_id") else None
            ),
            pattern_id=UUID(record["pattern_id"]) if record.get("pattern_id") else None,
            start_measure=record.get("start_measure"),
            end_measure=record.get("end_measure"),
            start_beat=record.get("start_beat"),
            end_beat=record.get("end_beat"),
            start_time_ms=record.get("start_time_ms"),
            end_time_ms=record.get("end_time_ms"),
            role=Role(record["role"]) if record.get("role") else None,
            transformation_type=(
                TransformationType(record["transformation_type"])
                if record.get("transformation_type")
                else None
            ),
            transformation_detail=record.get("transformation_detail"),
            is_canonical=record.get("is_canonical", False),
            narrative_function=(
                NarrativeFunction(record["narrative_function"])
                if record.get("narrative_function")
                else None
            ),
            confidence=record.get("confidence", 1.0),
            notes=record.get("notes"),
            metadata=record.get("metadata"),
        )
