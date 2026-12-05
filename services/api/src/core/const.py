from src.core.models.metadata.file import SourceType

# Krumhansl-Schmuckler key profiles
MAJOR_PROFILE = [
    6.35,
    2.23,
    3.48,
    2.33,
    4.38,
    4.09,
    2.52,
    5.19,
    2.39,
    3.66,
    2.29,
    2.88,
]
MINOR_PROFILE = [
    6.33,
    2.68,
    3.52,
    5.38,
    2.60,
    3.53,
    2.54,
    4.75,
    3.98,
    2.69,
    3.34,
    3.17,
]
KEY_NAMES = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

SUFFIX_TO_SOURCETYPE = {
    ".xml": SourceType.MUSICXML,
    ".musicxml": SourceType.MUSICXML,
    ".mscz": SourceType.MUSESCORE,
    ".gp": SourceType.GUITAR_PRO,
    ".gpx": SourceType.GUITAR_PRO,
    ".gp5": SourceType.GUITAR_PRO,
    ".mid": SourceType.MIDI,
    ".midi": SourceType.MIDI,
    ".mp3": SourceType.AUDIO,
    ".m4a": SourceType.AUDIO,
    ".aac": SourceType.AUDIO,
    ".wav": SourceType.AUDIO,
    ".flac": SourceType.AUDIO,
    ".pdf": SourceType.PDF_SCORE,
    ".mp4": SourceType.VIDEO,
    ".mkv": SourceType.VIDEO,
    ".jpg": SourceType.ARTWORK,
    ".jpeg": SourceType.ARTWORK,
    ".png": SourceType.ARTWORK,
    ".webp": SourceType.ARTWORK,
}
