"""
Registry of the enum catalogs.

Each enum used by the app is backed by a catalog table in the `music` schema
(`code` PK, `label`, `sort_order`), and every column that stores one of these
values has a foreign key to it. The database is the source of truth; this
registry maps each catalog table to its Python enum and its Swift enum so
`scripts/check_enums.py` can verify the three never drift apart.
"""

from dataclasses import dataclass
from enum import StrEnum

from src.core.models.analysis.analysis_layer import LayerType
from src.core.models.analysis.chord_annotation import HarmonicFunction
from src.core.models.analysis.musical_pattern import PatternType
from src.core.models.metadata.artist import ArtistType
from src.core.models.metadata.file import SourceType
from src.core.models.metadata.work import WorkForm, WorkType
from src.core.models.metadata.work_artist import WorkArtistRole
from src.core.models.metadata.work_edition import EditionType
from src.core.models.structure.part_section import (
    NarrativeFunction,
    Role,
    TransformationType,
)
from src.core.models.structure.section import SectionType
from src.core.models.structure.sub_part import Processing


@dataclass(frozen=True)
class Catalog:
    table: str                      # catalog table in the `music` schema
    python_enum: type[StrEnum]
    swift_enum: str                 # Swift enum name
    swift_file: str                 # path relative to the repo root


CATALOGS: list[Catalog] = [
    Catalog("artist_type", ArtistType, "ArtistType", "MusicApp/Models/Metadata/Artist.swift"),
    Catalog("work_type", WorkType, "WorkType", "MusicApp/Models/Metadata/Work.swift"),
    Catalog("work_form", WorkForm, "WorkForm", "MusicApp/Models/Metadata/Work.swift"),
    Catalog("edition_type", EditionType, "EditionType", "MusicApp/Models/Metadata/WorkEdition.swift"),
    Catalog("work_artist_role", WorkArtistRole, "WorkArtistRole", "MusicApp/Models/Metadata/WorkArtist.swift"),
    Catalog("source_type", SourceType, "SourceType", "MusicApp/Models/Metadata/File.swift"),
    Catalog("section_type", SectionType, "SectionType", "MusicApp/Models/Structure/Section.swift"),
    Catalog("part_role", Role, "PartRole", "MusicApp/Models/Structure/PartSection.swift"),
    Catalog("transformation_type", TransformationType, "TransformationType", "MusicApp/Models/Structure/PartSection.swift"),
    Catalog("narrative_function", NarrativeFunction, "NarrativeFunction", "MusicApp/Models/Structure/PartSection.swift"),
    Catalog("processing", Processing, "Processing", "MusicApp/Models/Structure/SubPart.swift"),
    Catalog("layer_type", LayerType, "LayerType", "MusicApp/Models/Analysis/AnalysisLayer.swift"),
    Catalog("pattern_type", PatternType, "PatternType", "MusicApp/Models/Analysis/MusicalPattern.swift"),
    Catalog("harmonic_function", HarmonicFunction, "HarmonicFunction", "MusicApp/Models/Analysis/ChordAnnotation.swift"),
]

# Catalogs that exist in the DB but have no enum in code (values are plain strings).
DB_ONLY_CATALOGS: dict[str, list[str]] = {
    "difficulty_level": ["beginner", "intermediate", "advanced", "expert"],
}
