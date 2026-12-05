"""
analysis/riff_detector.py — detect immediately-repeated note patterns ("riffs")
within a single part.

Scope: exact-match, back-to-back repeats only (e.g. a 2-measure riff played
4 times in a row in Verse 1). It does not detect the same idea recurring
later elsewhere in the piece, nor transposed/varied repeats — that's a
separate, harder problem tied to the MusicalIdea/IdeaRelation model.
"""

import logging
from dataclasses import dataclass
from typing import List, Optional, Tuple

from music21.stream import Part

logger = logging.getLogger(__name__)

# One event per note/chord/rest: (pitches, duration). pitches is None for a
# rest, or a tuple of MIDI numbers (sorted) for a note/chord.
_Event = Tuple[Optional[Tuple[int, ...]], float]


@dataclass
class RiffOccurrence:
    start_measure: int
    end_measure: int
    pattern_length: int  # number of note/chord/rest events in one repetition
    repeats: int
    pattern: Tuple[_Event, ...]  # the repeating unit itself, for cross-occurrence matching


class RiffDetector:
    """Finds the smallest repeating unit covering each run of back-to-back
    identical note patterns within a part."""

    def __init__(self, min_pattern_length: int = 4, min_repeats: int = 2, max_pattern_length: int = 32):
        self.min_pattern_length = min_pattern_length
        self.min_repeats = min_repeats
        self.max_pattern_length = max_pattern_length

    def find_repeats(self, part: Part) -> List[RiffOccurrence]:
        events, measure_numbers = self._extract_events(part)
        n = len(events)
        covered = [False] * n
        results: List[RiffOccurrence] = []

        i = 0
        while i < n:
            if covered[i]:
                i += 1
                continue

            best = self._best_repeat_at(events, i, n)
            if best is None:
                i += 1
                continue

            period, repeats, total_len = best
            results.append(
                RiffOccurrence(
                    start_measure=measure_numbers[i],
                    end_measure=measure_numbers[i + total_len - 1],
                    pattern_length=period,
                    repeats=repeats,
                    pattern=tuple(events[i : i + period]),
                )
            )
            for k in range(total_len):
                covered[i + k] = True
            i += total_len

        return results

    def _best_repeat_at(
        self, events: List[_Event], i: int, n: int
    ) -> Optional[Tuple[int, int, int]]:
        """Find the (period, repeats, total_len) starting at i that covers the
        most events, preferring the smallest period on ties."""
        best: Optional[Tuple[int, int, int]] = None
        max_period = min(self.max_pattern_length, (n - i) // self.min_repeats)

        for period in range(self.min_pattern_length, max_period + 1):
            pattern = events[i : i + period]
            if pattern != events[i + period : i + 2 * period]:
                continue
            if not self._has_note(pattern):
                continue

            repeats = 2
            while (
                i + (repeats + 1) * period <= n
                and events[i + repeats * period : i + (repeats + 1) * period] == pattern
            ):
                repeats += 1

            if repeats < self.min_repeats:
                continue

            total_len = repeats * period
            if best is None or total_len > best[2] or (total_len == best[2] and period < best[0]):
                best = (period, repeats, total_len)

        return best

    @staticmethod
    def _has_note(pattern: List[_Event]) -> bool:
        return any(pitches is not None for pitches, _ in pattern)

    @staticmethod
    def is_pitched_part(part: Part) -> bool:
        """Return True if the part contains at least one actual Note/Chord.

        Used to skip drum/percussion parts, whose Unpitched events have no
        real pitch and aren't riffs in the sense this detector cares about.
        """
        return any(el.isNote or el.isChord for el in part.flatten().notesAndRests)

    @staticmethod
    def _event_pitches(el) -> Optional[Tuple[int, ...]]:
        if el.isRest:
            return None
        if el.isChord:
            return tuple(sorted(p.midi for p in el.pitches))
        if el.isNote:
            return (el.pitch.midi,)
        if hasattr(el, "notes"):
            # PercussionChord — multiple simultaneous unpitched hits. No real
            # pitch, so use the notated staff position as a stand-in identity
            # for "which drum".
            return tuple(sorted(n.displayPitch().midi for n in el.notes))
        if hasattr(el, "displayPitch"):
            # A single Unpitched (percussion) hit.
            return (el.displayPitch().midi,)
        return None

    @staticmethod
    def _extract_events(part: Part) -> Tuple[List[_Event], List[int]]:
        stripped = part.stripTies()
        events: List[_Event] = []
        measure_numbers: List[int] = []

        for el in stripped.flatten().notesAndRests:
            pitches = RiffDetector._event_pitches(el)
            events.append((pitches, round(float(el.quarterLength), 4)))
            measure_numbers.append(el.measureNumber)

        return events, measure_numbers
