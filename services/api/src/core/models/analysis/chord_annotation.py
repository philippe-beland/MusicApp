from enum import StrEnum
from typing import List, Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field


class HarmonicFunction(StrEnum):
    TONIC = "tonic"
    DOMINANT = "dominant"
    SUBDOMINANT = "subdominant"
    PREDOMINANT = "predominant"
    SECONDARY_DOMINANT = "secondary_dominant"
    BORROWED = "borrowed"
    CHROMATIC = "chromatic"
    MODAL = "modal"


class ChordAnnotation(BaseModel):
    """
    Harmonic annotation at a precise score position.
    Linked to a section (not a part_section — harmony is instrument-independent).
    """

    id: UUID = Field(default_factory=uuid4)
    section_id: UUID
    analysis_layer_id: Optional[UUID] = None

    measure_number: int
    beat: float
    duration_beats: Optional[float] = None

    root_pitch: Optional[str] = None       # 'E', 'F#', 'Bb'
    chord_quality: Optional[str] = None    # 'minor', 'major', 'dim', 'aug', 'sus4'
    extensions: Optional[List[str]] = None # ['7', '9', 'b5']
    inversion: int = 0                     # 0=root, 1=first, 2=second
    bass_note: Optional[str] = None        # slash chord bass if different from root

    roman_numeral: Optional[str] = None
    key_context: Optional[str] = None
    harmonic_function: Optional[HarmonicFunction] = None
    modal_context: Optional[str] = None

    confidence: float = 1.0
    notes: Optional[str] = None
    metadata: Optional[dict] = None

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "section_id": str(self.section_id),
            "analysis_layer_id": (
                str(self.analysis_layer_id) if self.analysis_layer_id else None
            ),
            "measure_number": self.measure_number,
            "beat": self.beat,
            "duration_beats": self.duration_beats,
            "root_pitch": self.root_pitch,
            "chord_quality": self.chord_quality,
            "extensions": self.extensions,
            "inversion": self.inversion,
            "bass_note": self.bass_note,
            "roman_numeral": self.roman_numeral,
            "key_context": self.key_context,
            "harmonic_function": (
                self.harmonic_function.value if self.harmonic_function else None
            ),
            "modal_context": self.modal_context,
            "confidence": self.confidence,
            "notes": self.notes,
            "metadata": self.metadata,
        }

    @classmethod
    def from_db(cls, record: dict) -> "ChordAnnotation":
        return cls(
            id=UUID(record["id"]),
            section_id=UUID(record["section_id"]),
            analysis_layer_id=(
                UUID(record["analysis_layer_id"]) if record.get("analysis_layer_id") else None
            ),
            measure_number=record["measure_number"],
            beat=record["beat"],
            duration_beats=record.get("duration_beats"),
            root_pitch=record.get("root_pitch"),
            chord_quality=record.get("chord_quality"),
            extensions=record.get("extensions"),
            inversion=record.get("inversion", 0),
            bass_note=record.get("bass_note"),
            roman_numeral=record.get("roman_numeral"),
            key_context=record.get("key_context"),
            harmonic_function=(
                HarmonicFunction(record["harmonic_function"])
                if record.get("harmonic_function")
                else None
            ),
            modal_context=record.get("modal_context"),
            confidence=record.get("confidence", 1.0),
            notes=record.get("notes"),
            metadata=record.get("metadata"),
        )
