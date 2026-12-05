"""
parsers/midi.py — MIDI (.mid / .midi) parsing via music21.

music21 reads MIDI into the same Score structure as MusicXML, so all metadata
extraction (key, time signature, tempo, duration, parts) is shared with
MusicXMLParser. MIDI carries no title/composer in most files, so those come
from the filename on the caller's side.
"""

import logging
from pathlib import Path

from src.parsers.musicxml import MusicXMLParser

logger = logging.getLogger(__name__)


class MidiParser(MusicXMLParser):
    """Parses MIDI files; identical to MusicXMLParser apart from the log label."""

    def parse_score(self, filepath: str | Path):
        logger.info(f"\nParsing MIDI: {filepath}")
        return super().parse_score(filepath)
