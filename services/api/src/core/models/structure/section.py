import re
from enum import StrEnum
from typing import TYPE_CHECKING, Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field

if TYPE_CHECKING:
    from src.core.models.metadata.piece import Piece


class SectionType(StrEnum):
    INTRO = "intro"
    VERSE = "verse"
    PRE_CHORUS = "pre_chorus"
    CHORUS = "chorus"
    BRIDGE = "bridge"
    SOLO = "solo"
    OUTRO = "outro"
    INTERLUDE = "interlude"
    EXPOSITION = "exposition"
    DEVELOPMENT = "development"
    RECAPITULATION = "recapitulation"
    CODA = "coda"
    THEME = "theme"
    VARIATION = "variation"
    SCENE = "scene"
    TRANSITION = "transition"
    OTHER = "other"

    @classmethod
    def guess_from_label(cls, label: Optional[str]) -> "Optional[SectionType]":
        """Best-effort match of a free-text label (e.g. 'Verse 1') to a SectionType.

        Numbers are stripped and matching is done on whole words, so "Verse 1"
        and "Verse" both resolve to VERSE, while "Reverse" does not.
        """
        if not label:
            return None

        cleaned = re.sub(r"[\d/_-]+", " ", label.lower())
        words = cleaned.split()
        word_set = set(words)

        if {"pre", "chorus"} <= word_set or "prechorus" in word_set:
            return SectionType.PRE_CHORUS

        for word in words:
            section_type = _SINGLE_WORD_KEYWORDS.get(word)
            if section_type:
                return section_type
        return None


_SINGLE_WORD_KEYWORDS: dict[str, SectionType] = {
    "chorus": SectionType.CHORUS,
    "verse": SectionType.VERSE,
    "bridge": SectionType.BRIDGE,
    "intro": SectionType.INTRO,
    "introduction": SectionType.INTRO,
    "outro": SectionType.OUTRO,
    "interlude": SectionType.INTERLUDE,
    "solo": SectionType.SOLO,
    "exposition": SectionType.EXPOSITION,
    "development": SectionType.DEVELOPMENT,
    "recapitulation": SectionType.RECAPITULATION,
    "coda": SectionType.CODA,
    "variation": SectionType.VARIATION,
    "theme": SectionType.THEME,
    "scene": SectionType.SCENE,
    "transition": SectionType.TRANSITION,
}


class Section(BaseModel):
    """
    Represents a section of a piece, such as a verse, chorus, bridge, solo, etc. Can be hierarchical (e.g., a movement containing multiple sections).
    Can be used to analyze the structure of a piece and how different musical ideas are organized within it.
    """

    id: UUID = Field(default_factory=uuid4)

    piece_id: UUID
    parent_section_id: Optional[UUID]

    label: Optional[str] = None
    section_type: Optional[SectionType] = None

    start_measure: Optional[int] = None
    end_measure: Optional[int] = None
    start_time_ms: Optional[int] = None
    end_time_ms: Optional[int] = None

    key_context: Optional[str] = None
    time_signature: Optional[str] = None
    tempo_bpm: Optional[float] = None

    order_index: Optional[int] = None
    notes: Optional[str] = None

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "piece_id": str(self.piece_id),
            "parent_section_id": (
                str(self.parent_section_id) if self.parent_section_id else None
            ),
            "label": self.label,
            "section_type": self.section_type.value if self.section_type else None,
            "start_measure": self.start_measure,
            "end_measure": self.end_measure,
            "start_time_ms": self.start_time_ms,
            "end_time_ms": self.end_time_ms,
            "key_context": self.key_context,
            "time_signature": self.time_signature,
            "tempo_bpm": self.tempo_bpm,
            "order_index": self.order_index,
            "notes": self.notes,
        }

    @classmethod
    def from_db(
        cls,
        record: dict,
        piece: "Piece",
        parent_section: "Optional[Section]" = None,
    ) -> "Section":
        obj = cls(
            id=UUID(record["id"]),
            piece_id=piece.id,
            parent_section_id=parent_section.id if parent_section else None,
            label=record.get("label"),
            section_type=(
                SectionType(record["section_type"])
                if record.get("section_type")
                else None
            ),
            start_measure=record.get("start_measure"),
            end_measure=record.get("end_measure"),
            start_time_ms=record.get("start_time_ms"),
            end_time_ms=record.get("end_time_ms"),
            key_context=record.get("key_context"),
            time_signature=record.get("time_signature"),
            tempo_bpm=record.get("tempo_bpm"),
            order_index=record.get("order_index"),
            notes=record.get("notes"),
        )

        return obj
