import logging
from typing import cast
from uuid import UUID

from supabase import Client

from src.core.models.metadata.artist import Artist
from src.core.models.metadata.piece import Piece
from src.core.models.metadata.work import Work
from db.repository.load_functions import load_work

logger = logging.getLogger(__name__)


def find_artist_by_name(sb: Client, name: str) -> Artist | None:
    result = (
        sb.table("artist").select("*").ilike("name", name.strip()).limit(1).execute()
    )

    if not result.data:
        return None

    return Artist.from_db(cast(dict, result.data[0]))


def find_work_by_name(sb: Client, title: str, artist: Artist) -> Work | None:
    """Find a work with this title that is credited to `artist` (any role) via work_artist."""
    result = (
        sb.table("work")
        .select("id, work_artist!inner(artist_id)")
        .ilike("title", title.strip())
        .eq("work_artist.artist_id", str(artist.id))
        .limit(1)
        .execute()
    )

    if not result.data:
        return None

    # Reload so the work comes back with all of its artist associations.
    return load_work(sb, UUID(cast(dict, result.data[0])["id"]))


def find_piece_by_name(sb: Client, title: str, work: Work) -> Piece | None:
    result = (
        sb.table("piece")
        .select("*")
        .ilike("title", title.strip())
        .eq("work_id", str(work.id))
        .limit(1)
        .execute()
    )

    if not result.data:
        return None

    return Piece.from_db(cast(dict, result.data[0]), work=work)
