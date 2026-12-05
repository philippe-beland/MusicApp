"""
server.py — parse-only HTTP service for the MusicApp Swift client.

The Swift app owns the whole import pipeline (matching, upload, persistence).
This service only does what Swift cannot do natively: reading MusicXML,
MuseScore (.mscz) and MIDI files through music21 / the MuseScore CLI and
returning the extracted metadata as JSON. It never touches Supabase or Bunny.

Run:
    uvicorn server:app --host 0.0.0.0 --port 8000

Env:
    PARSE_API_KEY   if set, requests must send it in the `X-API-Key` header.
"""

import hmac
import logging
import os
import tempfile
from pathlib import Path
from uuid import uuid4

from fastapi import Depends, FastAPI, File, Header, HTTPException, UploadFile
from pydantic import BaseModel

from src.core.models.metadata.file import SourceType
from src.parsers.base_parser import BaseParser
from src.parsers.midi import MidiParser
from src.parsers.musescore import MuseScoreParser
from src.parsers.musicxml import MusicXMLParser
from src.utils.logger import setup_logging

setup_logging()
logger = logging.getLogger(__name__)

MAX_UPLOAD_BYTES = 50 * 1024 * 1024

# Only the types Swift cannot parse itself. Audio and PDF are handled on-device.
_SUFFIX_TO_PARSER: dict[str, tuple[SourceType, type[BaseParser]]] = {
    ".xml": (SourceType.MUSICXML, MusicXMLParser),
    ".musicxml": (SourceType.MUSICXML, MusicXMLParser),
    ".mscz": (SourceType.MUSESCORE, MuseScoreParser),
    ".mid": (SourceType.MIDI, MidiParser),
    ".midi": (SourceType.MIDI, MidiParser),
}

app = FastAPI(title="MusicApp parse service")


class PartInfo(BaseModel):
    name: str
    musicxml_part_id: str
    staff_count: int
    order_index: int


class SectionInfo(BaseModel):
    label: str
    section_type: str | None
    start_measure: int | None
    end_measure: int | None
    order_index: int


class ParseResult(BaseModel):
    source_type: str
    title: str | None = None
    piece_number: int | None = None
    composer: str | None = None
    lyricist: str | None = None
    librettist: str | None = None
    copyright: str | None = None
    contributors: dict[str, list[str]] | None = None
    key_signature: str | None = None
    time_signature: str | None = None
    tempo_bpm: float | None = None
    duration_ms: int | None = None
    parts: list[PartInfo] = []
    sections: list[SectionInfo] = []


def require_api_key(x_api_key: str | None = Header(default=None)) -> None:
    expected = os.environ.get("PARSE_API_KEY")
    if not expected:
        return
    if not x_api_key or not hmac.compare_digest(x_api_key, expected):
        raise HTTPException(status_code=401, detail="Invalid or missing API key")


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/parse", response_model=ParseResult, dependencies=[Depends(require_api_key)])
def parse(file: UploadFile = File(...)) -> ParseResult:
    """Parse a MusicXML, MuseScore or MIDI file and return its metadata."""
    suffix = Path(file.filename or "").suffix.lower()
    entry = _SUFFIX_TO_PARSER.get(suffix)
    if entry is None:
        raise HTTPException(
            status_code=415,
            detail=f"Unsupported file type '{suffix}'. "
            f"Supported: {', '.join(sorted(_SUFFIX_TO_PARSER))}",
        )
    source_type, parser_cls = entry

    with tempfile.TemporaryDirectory() as tmp_dir:
        path = Path(tmp_dir) / f"upload{suffix}"
        size = 0
        with path.open("wb") as out:
            while chunk := file.file.read(1024 * 1024):
                size += len(chunk)
                if size > MAX_UPLOAD_BYTES:
                    raise HTTPException(status_code=413, detail="File too large")
                out.write(chunk)

        try:
            return _parse_path(path, source_type, parser_cls())
        except HTTPException:
            raise
        except FileNotFoundError as e:  # MuseScore CLI missing on the host
            logger.error(f"Parser unavailable: {e}")
            raise HTTPException(status_code=501, detail=str(e))
        except Exception as e:
            logger.exception(f"Failed to parse '{file.filename}'")
            raise HTTPException(status_code=422, detail=f"Could not parse file: {e}")


def _parse_path(path: Path, source_type: SourceType, parser: BaseParser) -> ParseResult:
    meta = parser.parse(path)
    score = meta.music21

    parts: list[PartInfo] = []
    sections: list[SectionInfo] = []
    if score is not None and isinstance(parser, MusicXMLParser):
        for idx, part in enumerate(parser.playable_parts(score)):
            name = part.partName or f"Part {idx + 1}"
            parts.append(
                PartInfo(
                    name=name,
                    musicxml_part_id=(
                        f"P{idx + 1}"
                        if source_type == SourceType.MIDI  # music21 ids are meaningless there
                        else str(getattr(part, "id", None) or f"P{idx + 1}")
                    ),
                    staff_count=2 if "piano" in name.lower() else 1,
                    order_index=idx,
                )
            )
        for s in parser.extract_sections(score, uuid4()):
            sections.append(
                SectionInfo(
                    label=s.label or "",
                    section_type=s.section_type.value if s.section_type else None,
                    start_measure=s.start_measure,
                    end_measure=s.end_measure,
                    order_index=s.order_index or 0,
                )
            )

    return ParseResult(
        source_type=source_type.value,
        title=meta.title,
        piece_number=_to_int(meta.piece_number),
        composer=meta.composer,
        lyricist=meta.lyricist,
        librettist=meta.librettist,
        copyright=meta.copyright,
        contributors=meta.contributors,
        key_signature=meta.key_signature,
        time_signature=meta.time_signature,
        tempo_bpm=meta.tempo_bpm,
        duration_ms=meta.duration_ms,
        parts=parts,
        sections=sections,
    )


def _to_int(value) -> int | None:
    try:
        return int(str(value).strip())
    except (TypeError, ValueError):
        return None
