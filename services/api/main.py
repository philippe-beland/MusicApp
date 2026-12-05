import argparse
import logging
from pathlib import Path

from dotenv import load_dotenv

from src.core.const import SUFFIX_TO_SOURCETYPE
from src.files.file_loading import load_file
from src.utils.logger import setup_logging

setup_logging()
load_dotenv()

logger = logging.getLogger(__name__)


def process(path: Path | str) -> None:
    """Load a single file or recursively process a folder."""
    path = Path(path)

    if not path.exists():
        raise FileNotFoundError(f"Path does not exist: {path}")

    if path.is_file():
        load_file(path)
        return

    files = sorted(
        f
        for f in path.rglob("*")
        if f.is_file() and f.suffix.lower() in SUFFIX_TO_SOURCETYPE
    )
    logger.info(f"[folder] Found {len(files)} file(s) in '{path}'")

    ok, skipped = 0, 0
    for file in files:
        try:
            load_file(file)
            ok += 1
        except Exception as e:
            logger.error(f"[folder] Failed to load '{file.name}': {e}")
            skipped += 1

    logger.info(f"[folder] Done — {ok} loaded, {skipped} failed.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Load music files into the database.")
    parser.add_argument("path", type=str, help="Path to a file or folder to process.")
    args = parser.parse_args()

    process(args.path)
