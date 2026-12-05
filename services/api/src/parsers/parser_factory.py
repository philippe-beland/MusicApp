from src.core.models.metadata.file import SourceType
from src.parsers.audio import AudioParser
from src.parsers.base_parser import BaseParser
from src.parsers.midi import MidiParser
from src.parsers.musescore import MuseScoreParser
from src.parsers.musicxml import MusicXMLParser
from src.parsers.pdf import SheetPDFParser


class ParserFactory:
    """Factory that returns the appropriate parser for a given file."""

    _EXTENSION_MAP: dict[SourceType, type[BaseParser]] = {
        SourceType.MUSICXML: MusicXMLParser,
        SourceType.MUSESCORE: MuseScoreParser,
        SourceType.MIDI: MidiParser,
        SourceType.AUDIO: AudioParser,
        SourceType.PDF_SCORE: SheetPDFParser,
    }

    @classmethod
    def get_parser(cls, sourceType: SourceType) -> BaseParser:
        """Return the appropriate parser instance for *filepath*.

        Raises:
            ValueError: if the file extension is not supported.
        """
        parser_class = cls._EXTENSION_MAP.get(sourceType)
        if parser_class is None:
            supported = ", ".join(sorted(cls._EXTENSION_MAP))
            raise ValueError(
                f"Unsupported source type '{sourceType}'. "
                f"Supported types: {supported}"
            )

        return parser_class()
