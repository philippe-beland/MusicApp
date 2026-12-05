import logging
from pathlib import Path

from src.core.models.metadata.file import FileMetadata
from src.parsers.base_parser import BaseParser

logger = logging.getLogger(__name__)


class SheetPDFParser(BaseParser):
    """Base parser class that defines the interface for all parsers."""

    def parse(self, filepath: Path) -> FileMetadata:
        """Parse the given file and return an intermediate representation."""
        return FileMetadata()
