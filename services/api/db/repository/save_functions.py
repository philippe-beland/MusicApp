"""
SAVE FUNCTIONS

Each function upserts the model into Supabase (insert or update
on primary key conflict) and returns the same model instance.
"""

import logging
from typing import TypeVar

from pydantic import BaseModel
from supabase import Client

from src.core.models.analysis.analysis_layer import AnalysisLayer
from src.core.models.analysis.chord_annotation import ChordAnnotation
from src.core.models.analysis.musical_pattern import MusicalPattern
from src.core.models.metadata.artist import Artist
from src.core.models.metadata.credit import Credit
from src.core.models.metadata.file import File
from src.core.models.metadata.piece import Piece
from src.core.models.metadata.work import Work
from src.core.models.metadata.work_artist import WorkArtist
from src.core.models.structure.part import Part
from src.core.models.structure.part_section import PartSection
from src.core.models.structure.section import Section
from src.core.models.structure.sub_part import SubPart

logger = logging.getLogger(__name__)

T = TypeVar("T", bound=BaseModel)


def _upsert(sb: Client, table: str, model: T, label: str, indent: str = "") -> T:
    """Upsert `model.to_db()` into `table` (insert or update on primary key) and return the model."""
    sb.table(table).upsert(model.to_db()).execute()  # type: ignore[attr-defined]
    logger.info(f"{indent}[{table}] saved: {label}")
    return model


def save_artist(sb: Client, artist: Artist) -> Artist:
    return _upsert(sb, "artist", artist, artist.name)


def save_work_artist(sb: Client, wa: WorkArtist) -> WorkArtist:
    return _upsert(sb, "work_artist", wa, str(wa))


def save_work(sb: Client, work: Work) -> Work:
    """Save the work, then all its artist associations."""
    _upsert(sb, "work", work, work.title)
    for wa in work.artists:
        if wa.artist:
            save_artist(sb, wa.artist)
        save_work_artist(sb, wa)
    return work


def save_credit(sb: Client, credit: Credit) -> Credit:
    return _upsert(sb, "credit", credit, str(credit), "  ")


def save_piece(sb: Client, piece: Piece) -> Piece:
    """Save piece metadata, all its sub_parts, and all its source files."""
    _upsert(sb, "piece", piece, piece.title or str(piece.id))
    for sub_part in piece.parts:
        save_sub_part(sb, sub_part)
    for file in piece.files:
        save_file(sb, file)
    return piece


def save_part(sb: Client, part: Part) -> Part:
    return _upsert(sb, "part", part, str(part.name), "  ")


def save_sub_part(sb: Client, sub_part: SubPart) -> SubPart:
    return _upsert(sb, "sub_part", sub_part, str(sub_part.name), "  ")


def save_file(sb: Client, file: File) -> File:
    return _upsert(sb, "file", file, f"{file.source_type} — {file.storage_url}", "  ")


def save_analysis_layer(sb: Client, layer: AnalysisLayer) -> AnalysisLayer:
    return _upsert(sb, "analysis_layer", layer, str(layer.label))


def save_section(sb: Client, section: Section) -> Section:
    return _upsert(sb, "section", section, str(section.label))


def save_musical_pattern(sb: Client, pattern: MusicalPattern) -> MusicalPattern:
    return _upsert(sb, "musical_pattern", pattern, pattern.name)


def save_part_section(sb: Client, ps: PartSection) -> PartSection:
    return _upsert(sb, "part_section", ps, f"m{ps.start_measure}-{ps.end_measure}")


def save_chord_annotation(sb: Client, chord: ChordAnnotation) -> ChordAnnotation:
    return _upsert(sb, "chord_annotation", chord, f"m{chord.measure_number} b{chord.beat}")
