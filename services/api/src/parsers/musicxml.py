"""
parser/musicxml.py — music21 score parsing helpers.
"""

import logging
from pathlib import Path
from typing import List
from uuid import UUID

from music21 import clef as m21clef
from music21 import converter, expressions
from music21.stream import Score

from src.core.models.metadata.file import FileMetadata
from src.core.models.structure.section import Section, SectionType
from src.core.models.structure.sub_part import SubPart
from src.music_elements.instrument_matching import (
    find_instrument_by_name,
    find_variant_for_instrument,
)
from src.parsers.base_parser import BaseParser

logger = logging.getLogger(__name__)


class MusicXMLParser(BaseParser):
    """Stateless parser for MusicXML files. All methods return data."""

    def parse(self, filepath: Path) -> FileMetadata:
        """Parse the given MusicXML file and return extracted metadata."""
        score = self.parse_score(filepath)
        metadata = self.extract_piece_metadata(score)
        # sub_parts = self.extract_sub_parts(score, piece_id) # TODO
        return FileMetadata(
            **metadata,
            # parts=parts,
            music21=score,
        )

    def parse_score(self, filepath: str | Path) -> Score:
        filepath = Path(filepath)
        logger.info(f"\nParsing MusicXML: {filepath}")
        temp = converter.parse(filepath)
        if not isinstance(temp, Score):
            raise ValueError(f"Expected a Score object, got {type(temp)}")
        logger.info(f"  Parts found: {len(temp.parts)}")
        return temp

    # ── Private helpers — each returns a value ────────────────────────

    @staticmethod
    def _str(val) -> str | None:
        return str(val).strip() or None if val else None

    def _extract_identity(self, score: Score) -> dict:
        md = score.metadata
        if not md:
            return {}

        data: dict = {
            "title": self._str(md.title),
            "piece_number": self._str(md.movementNumber),
            "composer": self._str(md.composer),
            "lyricist": self._str(md.lyricist),
            "librettist": self._str(md.librettist),
            "copyright": self._str(md.copyright),
        }

        extras: dict[str, list[str]] = {}
        for contributor in md.contributors or []:
            role = contributor.role or "other"
            name = self._str(contributor.name)
            if name and role not in ("composer", "lyricist", "librettist"):
                extras.setdefault(role, []).append(name)
        if extras:
            data["contributors"] = extras

        return data

    def _extract_key_signature(self, flat) -> str | None:
        keys = flat.getElementsByClass("KeySignature")
        if not keys:
            return None
        try:
            return str(keys[0].asKey())
        except Exception:
            return str(keys[0])

    def _extract_time_signature(self, flat) -> str | None:
        time_sig = flat.getElementsByClass("TimeSignature")
        if not time_sig:
            return None
        ts = time_sig[0]
        return f"{ts.numerator}/{ts.denominator}"

    def _extract_tempo(self, flat) -> float | None:
        tempos = flat.getElementsByClass("MetronomeMark")
        if not tempos:
            return None
        return float(tempos[0].number) if tempos[0].number else None

    def _extract_duration_ms(self, score: Score, tempo_bpm: float | None) -> int | None:
        if not (score.duration and score.duration.quarterLength) or tempo_bpm is None:
            return None

        return int((score.duration.quarterLength / tempo_bpm) * 60 * 1000)

    # ── Public orchestrator ───────────────────────────────────────────

    def extract_piece_metadata(self, score: Score) -> dict:
        """Return a dict of all metadata extracted from the score."""
        data = self._extract_identity(score)

        flat = score.flatten()
        data["key_signature"] = self._extract_key_signature(flat)
        data["time_signature"] = self._extract_time_signature(flat)
        data["tempo_bpm"] = self._extract_tempo(flat)
        data["duration_ms"] = self._extract_duration_ms(score, data.get("tempo_bpm"))

        return {k: v for k, v in data.items() if v is not None}

    @staticmethod
    def _is_tab_part(part) -> bool:
        """Return True if this part is a tablature staff (TabClef or name contains 'tab')."""

        if part.flatten().getElementsByClass(m21clef.TabClef):
            return True
        name = (part.partName or "").lower()
        return "tab" in name.split()  # "tab" as a whole word, avoids "tabla"

    def playable_parts(self, score: Score) -> List:
        """Return score.parts with tablature-duplicate staves filtered out.

        Instruments like guitar/bass are often exported with both a standard
        notation staff and a tab staff for the same part — callers iterating
        score.parts directly (for analysis, display, etc.) should use this
        instead to avoid double-counting.
        """
        parts = []
        for part in score.parts:
            if self._is_tab_part(part):
                logger.info(f"  Skipping tab staff: {part.partName!r}")
                continue
            parts.append(part)
        return parts

    def extract_sub_parts(self, score: Score, piece_id: UUID) -> List[SubPart]:
        """Extract SubParts from the score, skipping tablature duplicates.

        Each SubPart is piece-level (no part_id yet — that is resolved when
        the Part is found or created in the Work during DB persistence).
        The `instrument` field is populated transiently for use in the
        parse→DB pipeline; it is not stored in the sub_part table.
        """
        sub_parts = []
        for idx, part in enumerate(self.playable_parts(score)):
            part_name = part.partName or f"Part {idx + 1}"

            staff_count = 2 if "piano" in part_name.lower() else 1

            transposition = None
            try:
                instr = part.getInstrument()
                if instr and instr.transposition:
                    transposition = instr.transposition.semitones
            except Exception:
                pass

            musicxml_id = getattr(part, "id", None) or f"P{idx + 1}"

            instrument = find_instrument_by_name(
                name=part_name,
                transposition=transposition,
            )
            variant = (
                find_variant_for_instrument(instrument, part_name)
                if instrument
                else None
            )

            sub_parts.append(
                SubPart(
                    piece_id=piece_id,
                    name=part_name,
                    staff_count=staff_count,
                    musicxml_part_id=str(musicxml_id),
                    order_index=idx,
                    instrument=instrument,
                    instrument_variant=variant,
                )
            )

        return sub_parts

    def _last_measure_number(self, score: Score) -> int | None:
        if not score.parts:
            return None
        measures = score.parts[0].getElementsByClass("Measure")
        return measures[-1].number if measures else None

    def extract_sections(self, score: Score, piece_id: UUID) -> List[Section]:
        """Extract formal sections from rehearsal marks embedded in the score.

        Each rehearsal mark becomes a Section boundary; the label is taken
        as-is and matched against SectionType on a best-effort basis. A
        score with no rehearsal marks yields no sections — there's nothing
        to extract, this isn't meant to infer structure algorithmically.
        """
        markers: dict[int, str] = {}
        for part in score.parts:
            for mark in part.flatten().getElementsByClass(expressions.RehearsalMark):
                label = self._str(mark.content)
                if label and mark.measureNumber not in markers:
                    markers[mark.measureNumber] = label

        if not markers:
            return []

        measure_numbers = sorted(markers)
        last_measure = self._last_measure_number(score)

        sections = []
        for idx, start_measure in enumerate(measure_numbers):
            end_measure = (
                measure_numbers[idx + 1] - 1
                if idx + 1 < len(measure_numbers)
                else last_measure
            )
            label = markers[start_measure]
            sections.append(
                Section(
                    piece_id=piece_id,
                    parent_section_id=None,
                    label=label,
                    section_type=SectionType.guess_from_label(label),
                    start_measure=start_measure,
                    end_measure=end_measure,
                    order_index=idx,
                )
            )

        return sections
