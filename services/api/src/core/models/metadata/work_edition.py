from enum import StrEnum


class EditionType(StrEnum):
    """Kind of release an edition of a work represents (catalog table `edition_type`)."""

    ALBUM = "album"
    COMPLETE_SCORE = "complete_score"
    EXPANDED = "expanded"
    STANDARD = "standard"
    LIVE = "live"
    DEMOS = "demos"
    OTHER = "other"
