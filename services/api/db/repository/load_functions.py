"""
LOAD FUNCTIONS

Each function fetches rows from Supabase and reconstructs
Python domain objects using the from_db() classmethods.
"""

import logging
from typing import Any, Optional
from uuid import UUID

from supabase import Client

from src.core.models.analysis.analysis_layer import AnalysisLayer
from src.core.models.analysis.chord_annotation import ChordAnnotation
from src.core.models.analysis.musical_pattern import MusicalPattern
from src.core.models.metadata.credit import Credit
from src.core.models.metadata.genres import Genre
from src.core.models.metadata.piece import Piece
from src.core.models.metadata.work import Work
from src.core.models.metadata.work_artist import WorkArtist
from src.core.models.structure.part_section import PartSection
from src.core.models.structure.section import Section
from src.core.models.metadata.file import File
from src.core.models.structure.part import Part
from src.core.models.structure.sub_part import SubPart

logger = logging.getLogger(__name__)


def _select(
    sb: Client,
    table: str,
    columns: str = "*",
    order: Optional[str] = None,
    **eq: Any,
) -> list[Any]:
    """`SELECT columns FROM table WHERE col = value [AND …] [ORDER BY order]`; returns the rows."""
    query = sb.table(table).select(columns)
    for column, value in eq.items():
        query = query.eq(column, str(value))
    if order:
        query = query.order(order)
    return query.execute().data  # type: ignore[return-value]


def _select_one(sb: Client, table: str, columns: str = "*", **eq: Any) -> Optional[dict]:
    """First matching row, or None."""
    query = sb.table(table).select(columns)
    for column, value in eq.items():
        query = query.eq(column, str(value))
    rows: list[Any] = query.limit(1).execute().data
    return rows[0] if rows else None


def load_work(sb: Client, work_id: UUID) -> Optional[Work]:
    """Load a work with all its artist associations."""
    record = _select_one(sb, "work", id=work_id)
    if not record:
        return None
    work = Work.from_db(record)
    work.artists = [
        WorkArtist.from_db(r)
        for r in _select(sb, "work_artist", "*, artist(*)", order="order_index", work_id=work.id)
    ]
    return work


def load_genre(sb: Client, genre_id: UUID) -> Optional[Genre]:
    record = _select_one(sb, "genre", id=genre_id)
    return Genre.from_db(record) if record else None


def load_credits(sb: Client, piece: Piece) -> list[Credit]:
    rows = _select(sb, "credit", "*, artist(*), instrument(*)", order="order_index", piece_id=piece.id)
    return [Credit.from_db(r) for r in rows]


def load_parts(sb: Client, work: Work) -> list[Part]:
    """Work-level instrument groups, with their instrument joined."""
    return [Part.from_db(r) for r in _select(sb, "part", "*, instrument(*)", work_id=work.id)]


def load_sub_parts(sb: Client, piece: Piece) -> list[SubPart]:
    return [SubPart.from_db(r) for r in _select(sb, "sub_part", order="order_index", piece_id=piece.id)]


def load_files(sb: Client, piece: Piece) -> list[File]:
    rows = _select(sb, "file", "*, instrument(*, instrument_family(name))", piece_id=piece.id)
    return [File.from_db(r) for r in rows]


def load_piece(sb: Client, piece_id: UUID) -> Optional[Piece]:
    """Load a piece with its parts and source files."""
    record = _select_one(sb, "piece", id=piece_id)
    if not record:
        return None

    piece = Piece.from_db(record)

    # Restore work_id that from_db() loses when no Work object is passed.
    if record.get("work_id"):
        piece.work = UUID(record["work_id"])

    if piece.genre_id:
        piece.genre = load_genre(sb, piece.genre_id)

    piece.parts = load_sub_parts(sb, piece)
    piece.files = load_files(sb, piece)
    piece.sections = load_sections(sb, piece)
    piece.credits = load_credits(sb, piece)
    return piece


def load_sections(sb: Client, piece: Piece) -> list[Section]:
    """Load all sections for a piece, with parent references resolved."""
    rows = _select(sb, "section", order="order_index", piece_id=piece.id)

    # Two-pass: create all sections first, then fix parent_section_id.
    # This avoids ordering assumptions (parent may appear after child in DB).
    section_map: dict[str, Section] = {}
    for r in rows:
        section = Section.from_db(r, piece, parent_section=None)
        section_map[str(section.id)] = section

    for r in rows:
        if r.get("parent_section_id"):
            section_map[r["id"]].parent_section_id = UUID(r["parent_section_id"])

    return list(section_map.values())


def load_analysis_layer(sb: Client, layer_id: UUID) -> Optional[AnalysisLayer]:
    record = _select_one(sb, "analysis_layer", id=layer_id)
    return AnalysisLayer.from_db(record) if record else None


def load_analysis_layers(sb: Client, piece: Piece) -> list[AnalysisLayer]:
    """Load all analysis layers for a piece."""
    return [AnalysisLayer.from_db(r) for r in _select(sb, "analysis_layer", piece_id=piece.id)]


def load_musical_pattern(sb: Client, pattern_id: UUID) -> Optional[MusicalPattern]:
    record = _select_one(sb, "musical_pattern", id=pattern_id)
    return MusicalPattern.from_db(record) if record else None


def load_part_sections(sb: Client, section: Section) -> list[PartSection]:
    """Load all part sections for a section."""
    return [PartSection.from_db(r) for r in _select(sb, "part_section", section_id=section.id)]


def load_chord_annotations(
    sb: Client,
    section: Section,
    layer: Optional[AnalysisLayer] = None,
) -> list[ChordAnnotation]:
    """Load all chord annotations for a section, ordered by position."""
    rows = _select(sb, "chord_annotation", order="measure_number", section_id=section.id)
    return [ChordAnnotation.from_db(r) for r in rows]
