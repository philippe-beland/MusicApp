"""
storage/upload.py — Bunny.net Storage file upload helpers.

Uploads files to one of three Bunny storage folders (artwork, audio, scores)
and returns the public CDN URL to be persisted in Supabase.

Required env vars:
    BUNNY_STORAGE_ZONE      — storage zone name (e.g. "my-zone")
    BUNNY_STORAGE_API_KEY   — storage API key (from Bunny dashboard)
    BUNNY_CDN_HOSTNAME      — pull zone hostname (e.g. "my-zone.b-cdn.net")
    BUNNY_STORAGE_HOSTNAME  — regional storage endpoint (e.g. "ny.storage.bunnycdn.com")
"""

import logging
import os
import unicodedata
from pathlib import Path

import requests
from strenum import StrEnum

from src.core.models.metadata.file import SourceType

logger = logging.getLogger(__name__)


def _sanitize(name: str) -> str:
    """Replace accented characters and whitespace to produce a safe filename."""
    normalized = unicodedata.normalize("NFKD", name)
    ascii_name = normalized.encode("ascii", "ignore").decode("ascii")
    return ascii_name.replace(" ", "_")


class Folder(StrEnum):
    ARTWORK = "artwork"
    AUDIO = "audio"
    SCORES = "scores"

    @classmethod
    def for_source_type(cls, source_type: SourceType) -> "Folder | None":
        mapping = {
            SourceType.AUDIO: cls.AUDIO,
            SourceType.MUSICXML: cls.SCORES,
            SourceType.MUSESCORE: cls.SCORES,
            SourceType.GUITAR_PRO: cls.SCORES,
            SourceType.MIDI: cls.SCORES,
            SourceType.PDF_SCORE: cls.SCORES,
            SourceType.ARTWORK: cls.ARTWORK,
        }
        folder = mapping.get(source_type)
        if folder is None:
            logger.warning(
                f"  [skip] No Bunny folder mapped for source type: {source_type}"
            )
        return folder


def check_bunny_config() -> None:
    """Raise if the required Bunny env vars are not set."""
    missing = [
        var
        for var in (
            "BUNNY_STORAGE_ZONE",
            "BUNNY_STORAGE_API_KEY",
            "BUNNY_CDN_HOSTNAME",
            "BUNNY_STORAGE_HOSTNAME",
        )
        if not os.environ.get(var)
    ]
    if missing:
        raise EnvironmentError(
            f"Missing Bunny env vars: {', '.join(missing)}. Check your .env file."
        )


def upload_file(
    file_path: Path,
    piece_id: str,
    folder: Folder,
    artist_name: str | None = None,
) -> str | None:
    """Upload a file to Bunny.net Storage and return its public CDN URL.

    Args:
        file_path:   Local path to the file to upload.
        piece_id:    Unique identifier used as part of the stored filename.
        folder:      Target folder — one of "artwork", "audio", or "scores".
        artist_name: Optional artist name prepended to the filename.

    Returns:
        Public CDN URL string on success, or None on failure.
    """
    if not file_path or not Path(file_path).exists():
        logger.warning(f"  [skip] File not found, skipping upload: {file_path}")
        return None

    storage_zone = os.environ.get("BUNNY_STORAGE_ZONE")
    api_key = os.environ.get("BUNNY_STORAGE_API_KEY")
    cdn_hostname = os.environ.get("BUNNY_CDN_HOSTNAME")
    storage_hostname = os.environ.get("BUNNY_STORAGE_HOSTNAME")

    if not storage_zone or not api_key or not cdn_hostname or not storage_hostname:
        logger.error(
            "  [err]  BUNNY_STORAGE_ZONE, BUNNY_STORAGE_API_KEY, BUNNY_CDN_HOSTNAME, and "
            "BUNNY_STORAGE_HOSTNAME must be set in .env"
        )
        return None

    filename = _sanitize(Path(file_path).name)
    prefix = f"{_sanitize(artist_name)}_" if artist_name else ""
    storage_path = f"{folder}/{prefix}{piece_id}_{filename}"
    upload_url = f"https://{storage_hostname}/{storage_zone}/{storage_path}"
    public_url = f"https://{cdn_hostname}/{storage_path}"

    try:
        with open(file_path, "rb") as f:
            response = requests.put(
                upload_url,
                headers={
                    "AccessKey": api_key,
                    "Content-Type": "application/octet-stream",
                },
                data=f,
                timeout=60,
            )
        response.raise_for_status()
        logger.info(f"  [ok]   Uploaded to Bunny ({folder}): {filename}")
        return public_url
    except Exception as e:
        logger.error(f"  [warn] Upload failed for {file_path}: {e}")
        return None
