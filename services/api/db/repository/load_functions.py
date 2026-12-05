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
from db.repository.helper_functions import load_files, load_sub_parts

logger = logging.getLogger(__name__)


def load_work(sb: Client, work_id: UUID) -> Optional[Work]:
    """Load a work with all its artist associations."""
    rows: list[Any] = (
        sb.table("work").select("*").eq("id", str(work_id)).limit(1).execute().data
    )
    if not rows:
        return None
    work = Work.from_db(rows[0])
    wa_rows: list[Any] = (
        sb.table("work_artist")
        .select("*, artist(*)")
        .eq("work_id", str(work.id))
        .order("order_index")
        .execute()
        .data
    )
    work.artists = [WorkArtist.from_db(r) for r in wa_rows]
    return work


def load_genre(sb: Client, genre_id: UUID) -> Optional[Genre]:
    rows: list[Any] = sb.table("genre").select("*").eq("id", str(genre_id)).limit(1).execute().data
    if not rows:
        return None
    return Genre.from_db(rows[0])


def load_credits(sb: Client, piece: Piece) -> list[Credit]:
    rows: list[Any] = (
        sb.table("credit")
        .select("*, artist(*), instrument(*)")
        .eq("piece_id", str(piece.id))
        .order("order_index")
        .execute()
        .data
    )
    return [Credit.from_db(r) for r in rows]


def load_piece(sb: Client, piece_id: UUID) -> Optional[Piece]:
    """Load a piece with its parts and source files."""
    result = sb.table("piece").select("*").eq("id", str(piece_id)).limit(1).execute()
    if not result.data:
        return None
    record = result.data[0]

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
    rows = (
        sb.table("section")
        .select("*")
        .eq("piece_id", str(piece.id))
        .order("order_index")
        .execute()
    ).data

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
    result = (
        sb.table("analysis_layer")
        .select("*")
        .eq("id", str(layer_id))
        .limit(1)
        .execute()
    )
    if not result.data:
        return None
    record = result.data[0]
    piece = load_piece(sb, UUID(record["piece_id"]))
    if not piece:
        raise ValueError(f"Piece {record['piece_id']} not found for layer {layer_id}")
    return AnalysisLayer.from_db(record, piece)


def load_analysis_layers(sb: Client, piece: Piece) -> list[AnalysisLayer]:
    """Load all analysis layers for a piece."""
    rows = (
        sb.table("analysis_layer").select("*").eq("piece_id", str(piece.id)).execute()
    ).data
    return [AnalysisLayer.from_db(r, piece) for r in rows]


def load_musical_pattern(sb: Client, pattern_id: UUID) -> Optional[MusicalPattern]:
    result = (
        sb.table("musical_pattern")
        .select("*")
        .eq("id", str(pattern_id))
        .limit(1)
        .execute()
    )
    if not result.data:
        return None
    return MusicalPattern.from_db(result.data[0])


def load_part_sections(sb: Client, section: Section) -> list[PartSection]:
    """Load all part sections for a section."""
    rows = (
        sb.table("part_section").select("*").eq("section_id", str(section.id)).execute()
    ).data
    return [PartSection.from_db(r) for r in rows]


def load_chord_annotations(
    sb: Client,
    section: Section,
    layer: Optional[AnalysisLayer] = None,
) -> list[ChordAnnotation]:
    """Load all chord annotations for a section, ordered by position."""
    rows = (
        sb.table("chord_annotation")
        .select("*")
        .eq("section_id", str(section.id))
        .order("measure_number")
        .execute()
    ).data
    return [ChordAnnotation.from_db(r) for r in rows]
