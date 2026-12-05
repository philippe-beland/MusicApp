"""
SAVE FUNCTIONS

Each function upserts the model into Supabase (insert or update
on primary key conflict) and returns the same model instance.
"""

import logging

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


def save_artist(sb: Client, artist: Artist) -> Artist:
    sb.table("artist").upsert(artist.to_db()).execute()
    logger.info(f"[artist] saved: {artist.name}")
    return artist


def save_work_artist(sb: Client, wa: WorkArtist) -> WorkArtist:
    sb.table("work_artist").upsert(wa.to_db()).execute()
    return wa


def save_work(sb: Client, work: Work) -> Work:
    """Save the work, then all its artist associations."""
    sb.table("work").upsert(work.to_db()).execute()
    for wa in work.artists:
        if wa.artist:
            save_artist(sb, wa.artist)
        save_work_artist(sb, wa)
    logger.info(f"[work] saved: {work.title}")
    return work


def save_credit(sb: Client, credit: Credit) -> Credit:
    sb.table("credit").upsert(credit.to_db()).execute()
    logger.info(f"  [credit] saved: {credit}")
    return credit


def save_piece(sb: Client, piece: Piece) -> Piece:
    """Save piece metadata, all its sub_parts, and all its source files."""
    sb.table("piece").upsert(piece.to_db()).execute()
    logger.info(f"[piece] saved: {piece.title or piece.id}")
    for sub_part in piece.parts:
        save_sub_part(sb, sub_part)
    for file in piece.files:
        save_file(sb, file)
    return piece


def save_part(sb: Client, part: Part) -> Part:
    sb.table("part").upsert(part.to_db()).execute()
    logger.info(f"  [part] saved: {part.name}")
    return part


def save_sub_part(sb: Client, sub_part: SubPart) -> SubPart:
    sb.table("sub_part").upsert(sub_part.to_db()).execute()
    logger.info(f"  [sub_part] saved: {sub_part.name}")
    return sub_part


def save_file(sb: Client, file: File) -> File:
    sb.table("file").upsert(file.to_db()).execute()
    logger.info(f"  [file] saved: {file.source_type} — {file.storage_url}")
    return file


def save_analysis_layer(sb: Client, layer: AnalysisLayer) -> AnalysisLayer:
    sb.table("analysis_layer").upsert(layer.to_db()).execute()
    logger.info(f"[analysis_layer] saved: {layer.label}")
    return layer


def save_section(sb: Client, section: Section) -> Section:
    sb.table("section").upsert(section.to_db()).execute()
    logger.info(f"[section] saved: {section.label}")
    return section


def save_musical_pattern(sb: Client, pattern: MusicalPattern) -> MusicalPattern:
    sb.table("musical_pattern").upsert(pattern.to_db()).execute()
    logger.info(f"[musical_pattern] saved: {pattern.name}")
    return pattern


def save_part_section(sb: Client, ps: PartSection) -> PartSection:
    sb.table("part_section").upsert(ps.to_db()).execute()
    logger.info(f"[part_section] saved: m{ps.start_measure}-{ps.end_measure}")
    return ps


def save_chord_annotation(sb: Client, chord: ChordAnnotation) -> ChordAnnotation:
    sb.table("chord_annotation").upsert(chord.to_db()).execute()
    logger.info(f"[chord_annotation] saved: m{chord.measure_number} b{chord.beat}")
    return chord
