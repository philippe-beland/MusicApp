"""
analysis/score_analyzer.py — exploratory music21 analysis of an already-parsed Score.

This is distinct from parsers/musicxml.py: the parser extracts the minimal
fields needed for the DB (Piece, Part). ScoreAnalyzer is the entry point for
the analysis branch — richer, exploratory introspection of the score itself
(algorithmic key estimate, ambitus, per-part structure) used to feed future
AnalysisLayer / Section / ChordAnnotation work.
"""

import logging
from dataclasses import dataclass, field
from typing import List, Optional

from music21.stream import Score

from src.music_elements.instrument_matching import find_instrument_by_name
from src.parsers.musicxml import MusicXMLParser

logger = logging.getLogger(__name__)


@dataclass
class PartSummary:
    name: str
    instrument: Optional[str]
    measure_count: int
    note_count: int
    ambitus: Optional[str]


@dataclass
class ScoreSummary:
    title: Optional[str]
    composer: Optional[str]
    key_signature: Optional[str]
    analyzed_key: Optional[str]
    time_signatures: List[str]
    tempo_bpm: Optional[float]
    measure_count: int
    duration_quarter_length: float
    ambitus: Optional[str]
    parts: List[PartSummary] = field(default_factory=list)

    def __str__(self) -> str:
        lines = [
            f"Title: {self.title or '(untitled)'}",
            f"Composer: {self.composer or '(unknown)'}",
            f"Key signature: {self.key_signature or '?'}  (analyzed: {self.analyzed_key or '?'})",
            f"Time signature(s): {', '.join(self.time_signatures) or '?'}",
            f"Tempo: {self.tempo_bpm or '?'} BPM",
            f"Measures: {self.measure_count}",
            f"Duration: {self.duration_quarter_length:.1f} quarter notes",
            f"Ambitus: {self.ambitus or '?'}",
            f"Parts ({len(self.parts)}):",
        ]
        for p in self.parts:
            lines.append(
                f"  - {p.name} ({p.instrument or '?'}): "
                f"{p.measure_count} measures, {p.note_count} notes, range {p.ambitus or '?'}"
            )
        return "\n".join(lines)


class ScoreAnalyzer:
    """Exploratory music21 analysis of a Score. Stateless aside from holding the score."""

    def __init__(self, score: Score):
        self.score = score

    def summarize(self) -> ScoreSummary:
        flat = self.score.flatten()
        md = self.score.metadata

        return ScoreSummary(
            title=str(md.title) if md and md.title else None,
            composer=str(md.composer) if md and md.composer else None,
            key_signature=self._key_signature(flat),
            analyzed_key=self._analyzed_key(),
            time_signatures=self._time_signatures(flat),
            tempo_bpm=self._tempo(flat),
            measure_count=self._measure_count(),
            duration_quarter_length=float(self.score.duration.quarterLength),
            ambitus=self._ambitus_str(self.score),
            parts=[
                self._part_summary(part)
                for part in MusicXMLParser().playable_parts(self.score)
            ],
        )

    def _measure_count(self) -> int:
        if not self.score.parts:
            return 0
        return len(self.score.parts[0].getElementsByClass("Measure"))

    @staticmethod
    def _key_signature(flat) -> Optional[str]:
        keys = flat.getElementsByClass("KeySignature")
        if not keys:
            return None
        try:
            return str(keys[0].asKey())
        except Exception:
            return str(keys[0])

    def _analyzed_key(self) -> Optional[str]:
        try:
            return str(self.score.analyze("key"))
        except Exception as e:
            logger.debug(f"Key analysis failed: {e}")
            return None

    @staticmethod
    def _time_signatures(flat) -> List[str]:
        labels: List[str] = []
        for ts in flat.getElementsByClass("TimeSignature"):
            label = f"{ts.numerator}/{ts.denominator}"
            if label not in labels:
                labels.append(label)
        return labels

    @staticmethod
    def _tempo(flat) -> Optional[float]:
        tempos = flat.getElementsByClass("MetronomeMark")
        if not tempos or not tempos[0].number:
            return None
        return float(tempos[0].number)

    @staticmethod
    def _ambitus_str(stream) -> Optional[str]:
        try:
            amb = stream.analyze("ambitus")
            if not amb or amb.pitchStart is None or amb.pitchEnd is None:
                return None
            return f"{amb.pitchStart} - {amb.pitchEnd}"
        except Exception:
            return None

    def _part_summary(self, part) -> PartSummary:
        part_name = part.partName or "Unnamed part"
        instrument = find_instrument_by_name(part_name)

        return PartSummary(
            name=part_name,
            instrument=instrument.name if instrument else None,
            measure_count=len(part.getElementsByClass("Measure")),
            note_count=len(part.flatten().notes),
            ambitus=self._ambitus_str(part),
        )
