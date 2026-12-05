from abc import ABC, abstractmethod
from pathlib import Path

from src.core.models.metadata.file import FileMetadata


class BaseParser(ABC):
    """Base parser class that defines the interface for all parsers."""

    @abstractmethod
    def parse(self, filepath: Path) -> FileMetadata:
        """Parse the given file and return an intermediate representation."""
        pass
