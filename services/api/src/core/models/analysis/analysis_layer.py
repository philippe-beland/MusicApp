from enum import StrEnum
from typing import Optional
from uuid import UUID, uuid4

from pydantic import BaseModel, Field

from src.core.models.metadata.piece import Piece


class LayerType(StrEnum):
    HUMAN = "human"
    AUTOMATIC = "automatic"
    HYBRID = "hybrid"


class AnalysisLayer(BaseModel):
    """
    Represents a single layer of analysis for a musical piece.
    Each layer can be created by a human analyst, generated automatically, or a combination of both

    Layers are to be thought of as in Photoshop: they can be stacked on top of each other, and each layer contains its own set of annotations, interpretations, and metadata.
    This allows for a flexible and modular approach to musical analysis, where different perspectives and insights can be layered together to form a comprehensive understanding of the piece.

    They can represent different types of analyses (e.g., harmonic, rhythmic, formal) and can be created and modified independently, while still being part of the same overall analysis of the piece.

    TODO: Initial draft. Will be modified and expanded once we start the analysis part.
    """

    id: UUID = Field(default_factory=uuid4)
    piece: Piece = Field(exclude=True)  # TODO: Change to piece_id only

    label: Optional[str] = None
    created_by: Optional[str] = None
    layer_type: Optional[LayerType] = None
    is_canonical: bool = False  # the "official" reference layer
    notes: Optional[str] = None

    @property
    def piece_id(self) -> UUID:
        return self.piece.id

    def to_db(self) -> dict:
        return {
            "id": str(self.id),
            "piece_id": str(self.piece_id),
            "label": self.label,
            "created_by": self.created_by,
            "layer_type": self.layer_type.value if self.layer_type else None,
            "is_canonical": self.is_canonical,
            "notes": self.notes,
        }

    @classmethod
    def from_db(cls, record: dict, piece: Piece) -> "AnalysisLayer":
        return cls(
            id=UUID(record["id"]),
            piece=piece,
            label=record.get("label"),
            created_by=record.get("created_by"),
            layer_type=(
                LayerType(record["layer_type"]) if record.get("layer_type") else None
            ),
            is_canonical=record.get("is_canonical", False),
            notes=record.get("notes"),
        )
