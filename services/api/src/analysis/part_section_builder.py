"""
analysis/part_section_builder.py — turns detected riff occurrences into
MusicalPattern + PartSection records (in-memory only — nothing here is persisted to the DB).

Each unique repeating pattern gets one MusicalPattern (the abstract identity).
Every occurrence of that pattern in any section gets one PartSection pointing
to the same MusicalPattern via pattern_id, with is_canonical=True on the first
occurrence and is_canonical=False (transformation_type=None, meaning exact repeat)
on all subsequent ones.
"""

import logging
from typing import Dict, List, Optional, Tuple
from uuid import UUID

from music21.stream import Part

from src.analysis.riff_detector import RiffDetector, _Event
from src.core.models.analysis.musical_pattern import MusicalPattern, PatternType
from src.core.models.structure.part_section import PartSection
from src.core.models.structure.section import Section

logger = logging.getLogger(__name__)


def _section_for_measure(sections: List[Section], measure: int) -> Optional[Section]:
    for section in sections:
        if (
            section.start_measure is not None
            and section.end_measure is not None
            and section.start_measure <= measure <= section.end_measure
        ):
            return section
    return None


def build_part_sections(
    parts: List[Part],
    sections: List[Section],
    min_pattern_length: int = 4,
    min_repeats: int = 2,
) -> Tuple[List[MusicalPattern], List[PartSection]]:
    """Detect repeated riffs per pitched part and return:
    - one MusicalPattern per unique repeating pattern (auto-named, intended to be curated)
    - one PartSection per occurrence, linked to its MusicalPattern via pattern_id

    Percussion parts are skipped entirely. Occurrences that fall outside any
    known section are dropped (PartSection requires a section_id).
    """
    detector = RiffDetector(
        min_pattern_length=min_pattern_length, min_repeats=min_repeats
    )
    patterns: List[MusicalPattern] = []
    part_sections: List[PartSection] = []

    for part in parts:
        if not RiffDetector.is_pitched_part(part):
            logger.info(f"  Skipping unpitched part: {part.partName!r}")
            continue

        part_name = part.partName or "Unnamed part"
        # pattern tuple → MusicalPattern (one per unique event sequence, per part)
        pattern_by_events: Dict[tuple[_Event, ...], MusicalPattern] = {}
        pattern_counter = 0

        for occ in detector.find_repeats(part):
            section = _section_for_measure(sections, occ.start_measure)
            if section is None:
                logger.info(
                    f"  No section for measures {occ.start_measure}-{occ.end_measure}, skipping"
                )
                continue

            musical_pattern = pattern_by_events.get(occ.pattern)
            is_canonical = musical_pattern is None

            if is_canonical:
                pattern_counter += 1
                musical_pattern = MusicalPattern(
                    name=f"{part_name} — pattern {pattern_counter}",
                    pattern_type=PatternType.RIFF,
                )
                pattern_by_events[occ.pattern] = musical_pattern
                patterns.append(musical_pattern)

            ps = PartSection(
                section_id=section.id,
                pattern_id=musical_pattern.id,
                is_canonical=is_canonical,
                start_measure=occ.start_measure,
                end_measure=occ.end_measure,
                notes=f"{occ.pattern_length}-event pattern x{occ.repeats}",
                part_name=part_name,
            )
            part_sections.append(ps)

    return patterns, part_sections
