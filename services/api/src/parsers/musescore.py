"""
parsers/musescore.py — MuseScore (.mscz) parsing via CLI conversion to MusicXML.

MuseScore's native format isn't read directly. Instead, the MuseScore CLI
exports a temporary MusicXML file, which is then handed off to
MusicXMLParser — no separate parsing logic needs to be maintained.
"""

import logging
import os
import shutil
import subprocess
import tempfile
from contextlib import contextmanager
from pathlib import Path
from typing import Iterator

from music21.stream import Score

from src.core.models.metadata.file import FileMetadata
from src.parsers.base_parser import BaseParser
from src.parsers.musicxml import MusicXMLParser

logger = logging.getLogger(__name__)

_CANDIDATE_BINARIES = [
    "mscore",
    "musescore4",
    "musescore3",
    "/Applications/MuseScore 4.app/Contents/MacOS/mscore",
    "/Applications/MuseScore 3.app/Contents/MacOS/mscore",
]


def _find_mscore_binary() -> str:
    env_path = os.environ.get("MSCORE_PATH")
    if env_path and Path(env_path).exists():
        return env_path

    for candidate in _CANDIDATE_BINARIES:
        if Path(candidate).is_absolute():
            if Path(candidate).exists():
                return candidate
        elif found := shutil.which(candidate):
            return found

    raise FileNotFoundError(
        "MuseScore CLI not found. Install MuseScore, or set the MSCORE_PATH "
        "environment variable to its executable path."
    )


class MuseScoreParser(BaseParser):
    """Parses MuseScore files by converting to MusicXML via the MuseScore CLI."""

    def parse(self, filepath: str | Path) -> FileMetadata:
        with self._convert_to_musicxml(Path(filepath)) as xml_path:
            return MusicXMLParser().parse(xml_path)

    def parse_score(self, filepath: str | Path) -> Score:
        with self._convert_to_musicxml(Path(filepath)) as xml_path:
            return MusicXMLParser().parse_score(xml_path)

    @staticmethod
    @contextmanager
    def _convert_to_musicxml(filepath: Path) -> Iterator[Path]:
        binary = _find_mscore_binary()

        with tempfile.TemporaryDirectory() as tmp_dir:
            xml_path = Path(tmp_dir) / f"{filepath.stem}.musicxml"
            logger.info(
                f"\nConverting MuseScore file via CLI: {filepath} -> {xml_path}"
            )

            result = subprocess.run(
                [binary, "-o", str(xml_path), str(filepath)],
                capture_output=True,
                text=True,
            )
            # The MuseScore CLI is known to crash on exit (SIGABRT) on some
            # systems after a successful export, so a non-zero exit code alone
            # doesn't mean the conversion failed — only check the output file.
            if not xml_path.exists() or xml_path.stat().st_size == 0:
                raise RuntimeError(
                    f"MuseScore conversion failed for '{filepath}' "
                    f"(exit {result.returncode}): {result.stderr.strip()}"
                )
            if result.returncode != 0:
                logger.warning(
                    f"MuseScore CLI exited with code {result.returncode} for "
                    f"'{filepath}', but the export file was written — continuing."
                )

            yield xml_path
