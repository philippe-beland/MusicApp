"""
parsers/audio.py — Audio file metadata extraction.

Uses mutagen for tag reading (ID3, Vorbis, MP4, APEv2, etc.) and
librosa for signal-level analysis (tempo, key estimation).
"""

import logging
import subprocess
import tempfile
from datetime import datetime
from pathlib import Path
from typing import Any

import librosa
import numpy as np
from mutagen._file import File as MutagenFile

from src.core.const import KEY_NAMES, MAJOR_PROFILE, MINOR_PROFILE
from src.core.models.metadata.file import FileMetadata
from src.parsers.base_parser import BaseParser

logger = logging.getLogger(__name__)


class AudioParser(BaseParser):
    """Stateless parser for audio files (MP3, WAV, FLAC, OGG, AAC, M4A, etc.)."""

    def parse(self, filepath: Path) -> FileMetadata:
        audio = self.parse_audio(filepath)
        metadata = self.extract_piece_metadata(audio)

        return FileMetadata(**metadata)

    def parse_audio(self, filepath: str | Path) -> Any:
        """Load the audio file via mutagen and return the FileType object."""
        filepath = Path(filepath)
        logger.info(f"\nParsing audio: {filepath}")
        audio = MutagenFile(filepath, easy=False)
        if audio is None:
            raise ValueError(
                f"Could not read audio file (unsupported format): {filepath}"
            )
        duration = getattr(audio.info, "length", None)
        logger.info(
            f"  Format: {type(audio).__name__}, duration: {duration:.1f}s"
            if duration
            else f"  Format: {type(audio).__name__}"
        )
        return audio

    # ── Tag extraction helpers ────────────────────────────────────────

    @staticmethod
    def _str(val) -> str | None:
        if val is None:
            return None
        # Unwrap mutagen MP4FreeForm bytes
        if isinstance(val, bytes):
            try:
                val = val.decode("utf-8")
            except UnicodeDecodeError:
                return None
        s = str(val).strip()
        return s or None

    def _extract_id3_tags(self, tags) -> dict:
        """Extract metadata from ID3 tags (MP3, AIFF)."""
        data = {}

        frame_map = {
            "TIT2": "title",
            "TCOM": "composer",
            "TPE1": "_artist",  # fallback for composer if no TCOM
            "TSRC": "isrc",
            "TCOP": "copyright",
        }
        for frame_id, field in frame_map.items():
            frame = tags.get(frame_id)
            if not frame:
                continue
            text = (
                frame.text[0] if hasattr(frame, "text") and frame.text else str(frame)
            )
            val = self._str(text)
            if val:
                data[field] = val

        # Use artist as composer fallback when TCOM is absent
        if "composer" not in data and "_artist" in data:
            data["composer"] = data["_artist"]
        data.pop("_artist", None)

        return data

    def _extract_vorbis_tags(self, tags) -> dict:
        """Extract metadata from Vorbis/FLAC/OGG/APEv2/MP4 style dict tags."""
        data = {}

        # ── Text fields ───────────────────────────────────────────────────
        text_map = [
            # (tag_key, internal_field)          # format: Vorbis / MP4 / APEv2
            ("title", "title"),
            ("TITLE", "title"),
            ("©nam", "title"),  # MP4 / iTunes
            ("©wrt", "composer"),  # MP4 / iTunes — preferred composer field
            ("composer", "composer"),
            ("COMPOSER", "composer"),
            ("artist", "_artist"),
            ("ARTIST", "_artist"),
            ("©ART", "_artist"),  # MP4 / iTunes performer
            ("albumartist", "_albumartist"),
            ("ALBUMARTIST", "_albumartist"),
            ("aART", "_albumartist"),  # MP4 / iTunes album artist
            ("isrc", "isrc"),
            ("ISRC", "isrc"),
            ("TSRC", "isrc"),
            ("copyright", "copyright"),
            ("COPYRIGHT", "copyright"),
            ("cprt", "copyright"),  # MP4 / iTunes
            ("genre", "genre"),
            ("GENRE", "genre"),
            ("©gen", "genre"),  # MP4 / iTunes
            ("lyrics", "lyrics"),
            ("LYRICS", "lyrics"),
            ("©lyr", "lyrics"),  # MP4 / iTunes
            ("comment", "comment"),
            ("COMMENT", "comment"),
            ("©cmt", "comment"),  # MP4 / iTunes
            ("language", "language"),
            ("LANGUAGE", "language"),
            ("encodedby", "_encoded_by"),
            ("©too", "_encoded_by"),  # MP4 / iTunes encoding tool
        ]

        for tag_key, field in text_map:
            if field in data:  # first match wins
                continue
            try:
                raw = tags.get(tag_key)
                if not raw:
                    continue
                if isinstance(raw, list):
                    if not raw:
                        continue
                    item = raw[0]
                elif isinstance(raw, (str, bytes)):
                    item = raw
                else:
                    continue  # skip non-text types (e.g. Picture blocks)
                val = self._str(item)
                if val:
                    data[field] = val
            except Exception:
                logger.debug(f"  [skip] Could not read tag '{tag_key}' — skipping.")

        # ── Composer fallback chain ───────────────────────────────────────
        # ©wrt (already handled above) → artist → album artist
        if "composer" not in data:
            for fallback in ("_artist", "_albumartist"):
                if fallback in data:
                    data["composer"] = data[fallback]
                    break

        # ── Numeric: BPM ─────────────────────────────────────────────────
        # tmpo is an integer atom in iTunes — bypass _str()
        for bpm_key in ("tmpo", "TBPM", "bpm", "BPM"):
            raw_tempo = tags.get(bpm_key)
            if raw_tempo:
                try:
                    val = raw_tempo[0] if isinstance(raw_tempo, list) else raw_tempo
                    data["tempo_bpm"] = float(str(val).strip())
                except (ValueError, TypeError):
                    pass
                break

        # ── Numeric: track number ─────────────────────────────────────────
        # trkn → (track_number, total_tracks) tuple in MP4
        # tracknumber → "3/12" string in Vorbis
        for track_key in ("trkn", "tracknumber", "TRACKNUMBER", "track", "TRACK"):
            raw = tags.get(track_key)
            if not raw:
                continue
            val = raw[0] if isinstance(raw, list) else raw
            try:
                if isinstance(val, tuple):  # MP4: (3, 12)
                    data["piece_number"] = int(val[0])
                    # if val[1]:
                    #     data["total_tracks"] = int(val[1])
                else:  # Vorbis: "3/12" or "3"
                    parts = str(val).split("/")
                    data["piece_number"] = int(parts[0].strip())
                    # if len(parts) > 1 and parts[1].strip():
                    #     data["total_tracks"] = int(parts[1].strip())
            except (ValueError, TypeError):
                pass
            break

        # TODO: NOT SURE IF I'M KEEPING THIS OR NOT....
        # ── Numeric: disc number ──────────────────────────────────────────
        # for disc_key in ("disk", "discnumber", "DISCNUMBER"):
        #     raw = tags.get(disc_key)
        #     if not raw:
        #         continue
        #     val = raw[0] if isinstance(raw, list) else raw
        #     try:
        #         if isinstance(val, tuple):  # MP4: (1, 2)
        #             data["disc_number"] = int(val[0])
        #         else:  # Vorbis: "1/2" or "1"
        #             data["disc_number"] = int(str(val).split("/")[0].strip())
        #     except (ValueError, TypeError):
        #         pass
        #     break

        # ── Year ──────────────────────────────────────────────────────────
        # iTunes stores full date ("1991-07-30") or just year ("1991")
        for year_key in ("©day", "date", "DATE", "year", "YEAR", "TDRC"):
            raw = tags.get(year_key)
            if not raw:
                continue
            val = self._str(raw[0] if isinstance(raw, list) else raw)
            if val:
                for fmt in ("%Y-%m-%d", "%Y-%m", "%Y"):
                    try:
                        data["release_date"] = datetime.strptime(val.strip(), fmt)
                        break
                    except ValueError:
                        continue
            break

        # ── iTunes Store identifiers ──────────────────────────────────────
        for itunes_key in ("cnID",):
            raw = tags.get(itunes_key)
            if raw:
                try:
                    val = raw[0] if isinstance(raw, list) else raw
                    data["itunes_store_id"] = str(int(str(val).strip()))
                except (ValueError, TypeError):
                    pass

        # ── Cleanup internal fields ───────────────────────────────────────
        for key in ("_artist", "_albumartist", "_encoded_by", "release_date"):
            data.pop(key, None)

        return data

    def _extract_tags(self, audio) -> dict:
        """Dispatch to the right tag extractor based on tag type."""
        if audio.tags is None:
            return {}
        tag_type = type(audio.tags).__name__
        if tag_type == "ID3":
            return self._extract_id3_tags(audio.tags)
        return self._extract_vorbis_tags(audio.tags)

    # ── Librosa audio analysis ────────────────────────────────────────

    @staticmethod
    def _estimate_key(chroma_mean) -> str:
        """Krumhansl-Schmuckler key-finding algorithm."""

        major = np.array(MAJOR_PROFILE)
        minor = np.array(MINOR_PROFILE)

        best_score = -np.inf
        best_key = "C major"
        for i in range(12):
            rotated = np.roll(chroma_mean, -i)
            for profile, mode in ((major, "major"), (minor, "minor")):
                corr = float(np.corrcoef(rotated, profile)[0, 1])
                if corr > best_score:
                    best_score = corr
                    best_key = f"{KEY_NAMES[i]} {mode}"
        return best_key

    @staticmethod
    def _analyze_audio(filepath: str | Path) -> dict:
        """Estimate tempo (BPM) and key signature from the audio signal."""
        data = {}
        filepath = Path(filepath)

        try:
            # For formats PySoundFile can't read (M4A, AAC, MP3),
            # decode to a temporary WAV via ffmpeg first
            suffix = filepath.suffix.lower()
            if suffix in (".m4a", ".aac", ".mp3", ".ogg", ".wma"):
                with tempfile.NamedTemporaryFile(suffix=".wav", delete=True) as tmp:
                    subprocess.run(
                        [
                            "ffmpeg",
                            "-y",
                            "-i",
                            str(filepath),
                            "-t",
                            "120",  # max 120s — same limit as before
                            "-ar",
                            "22050",  # downsample for speed
                            "-ac",
                            "1",  # mono
                            "-f",
                            "wav",
                            tmp.name,
                        ],
                        check=True,
                        capture_output=True,  # suppress ffmpeg console output
                    )
                    y, sr = librosa.load(tmp.name, sr=None, mono=True)
            else:
                y, sr = librosa.load(filepath, sr=None, mono=True, duration=120.0)

            # Tempo
            tempo, _ = librosa.beat.beat_track(y=y, sr=sr)
            if tempo is not None:
                bpm = float(np.atleast_1d(tempo)[0])
                if bpm > 0:
                    data["tempo_bpm"] = round(bpm, 1)

            # Key via chroma CQT
            chroma = librosa.feature.chroma_cqt(y=y, sr=sr)
            data["key_signature"] = AudioParser._estimate_key(chroma.mean(axis=1))

        except subprocess.CalledProcessError as exc:
            logger.warning(
                f"ffmpeg conversion failed for {filepath}: {exc.stderr.decode()}"
            )
        except Exception as exc:
            logger.warning(f"librosa analysis failed for {filepath}: {exc}")

        return data

    # ── Public interface ──────────────────────────────────────────────

    def extract_artwork(self, filepath: Path) -> tuple[bytes, str] | None:
        """Extract embedded cover art from audio tags.

        Returns:
            A (data, suffix) tuple (e.g. (b'...', '.jpg')) on success, or None
            if no artwork is found.
        """
        try:
            audio = MutagenFile(filepath, easy=False)
        except Exception:
            return None
        if audio is None or audio.tags is None:
            return None

        tag_type = type(audio.tags).__name__
        if tag_type == "MP4Tags":
            from mutagen.mp4 import MP4Cover

            covr = audio.tags.get("covr")
            if covr:
                suffix = (
                    ".png" if covr[0].imageformat == MP4Cover.FORMAT_PNG else ".jpg"
                )
                return bytes(covr[0]), suffix
        elif tag_type == "ID3":
            apic = audio.tags.get("APIC:")
            if apic:
                return apic.data, ".jpg"

        return None

    def extract_piece_metadata(self, audio: Any) -> dict:
        """Extract all available metadata from the mutagen FileType object."""
        data = {}

        # Duration from stream info
        if hasattr(audio, "info") and hasattr(audio.info, "length"):
            data["duration_ms"] = int(audio.info.length * 1000)

        # Tag-based metadata
        data.update(self._extract_tags(audio))

        # Signal-level analysis (only if librosa is available)
        if hasattr(audio, "filename"):
            data.update(self._analyze_audio(audio.filename))

        return {k: v for k, v in data.items() if v is not None}
