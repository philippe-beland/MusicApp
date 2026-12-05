"""
utils/logger.py — Configure root logger once at startup.
Call setup_logging() from main.py or your API entrypoint.
All other modules just use logging.getLogger(__name__).
"""

import logging
import sys


def setup_logging(level: str = "INFO") -> None:
    logging.basicConfig(
        level=getattr(logging, level.upper(), logging.INFO),
        format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
        datefmt="%H:%M:%S",
        stream=sys.stdout,
        force=True,
    )
