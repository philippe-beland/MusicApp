import logging
from typing import Any

from supabase import Client

from src.core.models.metadata.file import File
from src.core.models.metadata.piece import Piece
from src.core.models.metadata.work import Work
from src.core.models.structure.part import Part
from src.core.models.structure.sub_part import SubPart

logger = logging.getLogger(__name__)


def load_parts(sb: Client, work: Work) -> list[Part]:
    rows: list[Any] = (
        sb.table("part")
        .select("*, instrument(*)")
        .eq("work_id", str(work.id))
        .execute()
    ).data
    return [Part.from_db(r) for r in rows]


def load_sub_parts(sb: Client, piece: Piece) -> list[SubPart]:
    rows: list[Any] = (
        sb.table("sub_part")
        .select("*")
        .eq("piece_id", str(piece.id))
        .order("order_index")
        .execute()
    ).data
    return [SubPart.from_db(r) for r in rows]


def load_files(sb: Client, piece: Piece) -> list[File]:
    rows: list[Any] = (
        sb.table("file").select("*, instrument(*, instrument_family(name))").eq("piece_id", str(piece.id)).execute()
    ).data
    return [File.from_db(r) for r in rows]
