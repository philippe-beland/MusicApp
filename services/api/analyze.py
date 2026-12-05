import argparse
import logging
from pathlib import Path
from uuid import uuid4, UUID

from src.analysis.part_section_builder import build_part_sections
from src.analysis.score_analyzer import ScoreAnalyzer
from src.parsers.musescore import MuseScoreParser
from src.parsers.musicxml import MusicXMLParser
from src.utils.logger import setup_logging

setup_logging()

logger = logging.getLogger(__name__)


def analyze(filepath: Path | str) -> None:
    """Open a MusicXML or MuseScore file and print an exploratory analysis summary."""
    filepath = Path(filepath)
    opener = (
        MuseScoreParser() if filepath.suffix.lower() == ".mscz" else MusicXMLParser()
    )

    musicxml = MusicXMLParser()

    score = opener.parse_score(filepath)
    summary = ScoreAnalyzer(score).summarize()
    print(summary)

    sections = musicxml.extract_sections(score, piece_id=uuid4())
    if sections:
        print(f"\nSections ({len(sections)}):")
        for s in sections:
            type_str = f" [{s.section_type.value}]" if s.section_type else ""
            print(
                f"  - {s.label}{type_str}: measures {s.start_measure}-{s.end_measure}"
            )
    else:
        print("\nSections: none found (no rehearsal marks in the file)")

    print("\nMusical ideas (riffs):")
    parts = musicxml.playable_parts(score)
    patterns, part_sections = build_part_sections(parts, sections)

    if not part_sections:
        print("  none found")
    else:
        # Group by part name, preserving order of first appearance
        pss_by_part: dict[str, list] = {}
        for ps in part_sections:
            pss_by_part.setdefault(ps.part_name or "Unnamed part", []).append(ps)

        pattern_label: dict[UUID, str] = {}

        for part_name, pss in pss_by_part.items():
            print(f"  {part_name}:")
            canonical_idx_by_pattern: dict[UUID, int] = {}
            for idx, ps in enumerate(pss, start=1):
                pid = ps.pattern_id
                if ps.is_canonical and pid not in canonical_idx_by_pattern:
                    canonical_idx_by_pattern[pid] = idx
                    if pid not in pattern_label:
                        pattern_label[pid] = f"Idea {idx}"

                section = next((s for s in sections if s.id == ps.section_id), None)
                section_label = f" [{section.label}]" if section else ""

                if ps.is_canonical:
                    origin = "canonical"
                else:
                    canon_idx = canonical_idx_by_pattern.get(pid)
                    origin = f"repeat of Idea {canon_idx}" if canon_idx else "repeat"

                idea_label = f"Idea {idx}"
                print(
                    f"    - {idea_label} ({origin}) — "
                    f"measures {ps.start_measure}-{ps.end_measure}{section_label}: {ps.notes}"
                )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description="Analyze a MusicXML file with music21."
    )
    parser.add_argument("path", type=str, help="Path to a MusicXML file.")
    args = parser.parse_args()

    analyze(args.path)
