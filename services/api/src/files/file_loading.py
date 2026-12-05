import dataclasses
import logging
import re
import tempfile
from pathlib import Path

from src.core.const import SUFFIX_TO_SOURCETYPE
from src.core.models.metadata.artist import Artist
from src.core.models.metadata.file import File, FileMetadata, SourceType
from src.core.models.metadata.piece import Piece
from src.core.models.metadata.work import Work
from src.core.models.metadata.work_artist import WorkArtist, WorkArtistRole
from db.client import Client, get_supabase
from db.matching import find_artist_by_name, find_piece_by_name, find_work_by_name
from db.repository.save_functions import save_artist, save_file, save_piece, save_work
from src.music_elements.instrument_matching import find_instrument_by_name
from src.parsers.parser_factory import ParserFactory
from src.storage.upload import Folder, check_bunny_config, upload_file

logger = logging.getLogger(__name__)


def load_file(filepath: Path | str) -> Piece | None:
    """
    Load a file, extract metadata and parts, and return a Piece object.

    For artwork image files (.jpg, .png, etc.) the URL is stored on the work
    instead of creating a File entity, and None is returned.
    For audio files, embedded cover art is also extracted and uploaded.
    """
    path = Path(filepath)

    if not path.exists():
        raise FileNotFoundError(f"File {path} does not exist.")

    source_type = SUFFIX_TO_SOURCETYPE.get(path.suffix.lower())
    if source_type is None:
        raise ValueError(f"Unsupported file type: {path.suffix}")

    check_bunny_config()

    sb = get_supabase()

    # Artwork images belong to the work, not a piece
    if source_type == SourceType.ARTWORK:
        path_metadata = get_metadata_from_filepath(path)
        artist = _get_or_create_artist(sb, path_metadata.artist_name)
        work = _get_or_create_work(sb, path_metadata.work_title, artist)
        _upload_artwork(path, work, sb)
        return None

    metadata = parse_file(path)
    piece = find_existing_entities(sb, metadata)

    if not metadata.source_type:
        raise ValueError("Source type is required in metadata to create File entity.")

    instrument = (
        find_instrument_by_name(metadata.instrument_name)
        if metadata.instrument_name
        else None
    )
    folder = Folder.for_source_type(metadata.source_type)
    if not folder:
        raise ValueError(
            f"No storage folder mapped for source type: {metadata.source_type}"
        )

    storage_url = upload_file(
        path, str(piece.id), folder, artist_name=metadata.artist_name
    )
    if not storage_url:
        raise RuntimeError(
            f"Upload failed for '{path.name}' — check Bunny env vars and logs."
        )

    file = File(
        source_type=metadata.source_type,
        instrument=instrument,
        storage_url=storage_url,
        is_primary=True,
        piece_id=piece.id,
    )

    piece.files.append(file)

    save_piece(sb, piece)
    save_file(sb, file)

    # Extract and upload embedded cover art from audio files
    if metadata.source_type == SourceType.AUDIO and isinstance(piece.work, Work):
        _try_upload_embedded_artwork(path, piece.work, sb)

    return piece


def parse_file(filepath: Path) -> FileMetadata:
    """Parse the file to extract metadata and parts."""
    source_type = SUFFIX_TO_SOURCETYPE.get(filepath.suffix.lower())

    if source_type is None:
        raise ValueError(f"Unsupported file type: {filepath.suffix}")

    path_metadata = get_metadata_from_filepath(filepath)

    parser = ParserFactory.get_parser(source_type)
    file_metadata = parser.parse(filepath)

    combined_metadata = combine_metadata(path_metadata, file_metadata)

    combined_metadata.source_type = source_type

    return combined_metadata


def get_metadata_from_filepath(path: Path) -> FileMetadata:
    """Extract metadata from the file path based on the expected directory structure."""
    piece_infos = path.stem.split(" - ")

    piece_number = (
        int(path.stem.split()[0])
        if len(path.stem.split()) > 1 and path.stem.split()[0].isdigit()
        else None
    )
    title = piece_infos[1] if len(piece_infos) > 1 else path.stem
    if piece_number is not None:
        title = re.sub(r"^\d+\s*[-.]?\s*", "", title).strip() or title
    instrument_name = piece_infos[2] if len(piece_infos) > 2 else None
    artist_name = path.parent.parent.name

    work_infos = path.parent.name
    work_number = work_infos.split("-")[0] if len(work_infos.split("-")) > 1 else None
    work_title = (
        work_infos.split("-", 1)[1].strip()
        if len(work_infos.split("-")) > 1
        else work_infos
    )

    return FileMetadata(
        artist_name=artist_name,
        work_title=work_title,
        work_number=work_number,
        title=title,
        piece_number=piece_number,
        instrument_name=instrument_name,
    )


def combine_metadata(metadata1: FileMetadata, metadata2: FileMetadata) -> FileMetadata:
    """Combine metadata extracted from 2 sources, giving precedence to the first."""
    combined = {}
    for field in dataclasses.fields(FileMetadata):
        val_1 = getattr(metadata1, field.name)
        val_2 = getattr(metadata2, field.name)
        combined[field.name] = val_1 if val_1 is not None else val_2

    return FileMetadata(**combined)


def _get_or_create_artist(sb, name: str | None) -> Artist:
    if not name:
        name = "Unknown"

    artist = find_artist_by_name(sb, name)

    if not artist:
        artist = Artist(name=name)
        save_artist(sb, artist)
    else:
        logger.info(f"Found existing artist: {artist.name}")

    return artist


def _get_or_create_work(sb, title: str | None, artist: Artist) -> Work:
    if not title:
        title = "Unknown"

    work = find_work_by_name(sb, title, artist)

    if not work:
        clean_title = title.split(" - ")[1] if " - " in title else title
        work = Work(title=clean_title)
        work.artists.append(
            WorkArtist(
                work_id=work.id,
                artist_id=artist.id,
                role=WorkArtistRole.COMPOSER,
                artist=artist,
            )
        )
        save_work(sb, work)
    else:
        logger.info(f"Found existing work: {work.title} by {artist.name}")

    return work


def _get_or_create_piece(sb, title: str | None, work: Work) -> Piece | None:
    if not title:
        raise ValueError("Piece title is required to find or create a Piece.")

    piece = find_piece_by_name(sb, title, work)

    return piece


def _upload_artwork(path: Path, work: Work, sb) -> None:
    """Upload an image file as artwork for the work and persist the CDN URL."""
    url = upload_file(path, str(work.id), Folder.ARTWORK)
    if not url:
        raise RuntimeError(
            f"Artwork upload failed for '{path.name}' — check Bunny env vars and logs."
        )
    work.artwork_url = url
    save_work(sb, work)
    logger.info(f"[artwork] stored for work '{work.title}': {url}")


def _try_upload_embedded_artwork(path: Path, work: Work, sb) -> None:
    """Extract cover art embedded in audio tags and upload it as artwork for the work."""
    from src.parsers.audio import AudioParser

    result = AudioParser().extract_artwork(path)
    if not result:
        return

    artwork_data, suffix = result
    with tempfile.NamedTemporaryFile(suffix=suffix, delete=False) as tmp:
        tmp.write(artwork_data)
        tmp_path = Path(tmp.name)

    try:
        _upload_artwork(tmp_path, work, sb)
    finally:
        tmp_path.unlink(missing_ok=True)


def find_existing_entities(
    sb: Client,
    metadata: FileMetadata,
) -> Piece:
    """"""
    artist = _get_or_create_artist(sb, metadata.artist_name)
    work = _get_or_create_work(sb, metadata.work_title, artist)
    piece = _get_or_create_piece(sb, metadata.title, work)

    if piece:
        logger.info(f"Found existing piece: {piece.title} in work {work.title}")
        metadata = combine_metadata(piece.get_metadata(), metadata)
    else:
        piece = Piece(work=work)

    piece.update_metadata(metadata)

    return piece
