"""
music_elements/instrument_matching.py

Instrument and variant lookup by name or alias, backed by the DB.

Both registries are built lazily on first call and cached for the process
lifetime. If the DB is unreachable all lookups return None without crashing.

Variant registry keys are "{instrument_id}:{alias}" so two instruments can
share a variant name ('Electric' on Guitar and on Organ) without collision.
"""

import logging
import os
from typing import Any, Optional

from supabase import create_client

from src.core.models.music_elements.instrument import Instrument
from src.core.models.music_elements.instrument_variant import InstrumentVariant

logger = logging.getLogger(__name__)

_REGISTRY: dict[str, Instrument] | None = None
_VARIANT_REGISTRY: dict[str, InstrumentVariant] | None = None


def _build_registry() -> dict[str, Instrument]:
    global _REGISTRY, _VARIANT_REGISTRY
    url = os.environ.get("SUPABASE_URL")
    key = os.environ.get("SUPABASE_KEY")
    if not url or not key:
        logger.debug(
            "SUPABASE_URL/SUPABASE_KEY not set — instrument matching unavailable"
        )
        _REGISTRY = {}
        _VARIANT_REGISTRY = {}
        return _REGISTRY

    try:
        sb = create_client(url, key)

        # ── Instrument registry ──────────────────────────────────────────
        rows: list[Any] = (
            sb.table("instrument").select("*, instrument_family(name)").execute().data
        )
        instruments = [Instrument.from_db(r) for r in rows]

        registry: dict[str, Instrument] = {}
        for instr in instruments:
            registry[instr.name.lower()] = instr
        for instr in instruments:
            for alias in instr.aliases:
                registry.setdefault(alias.lower(), instr)

        _REGISTRY = registry
        logger.debug(f"Instrument registry loaded: {len(_REGISTRY)} entries")

        # ── Variant registry — keyed by "{instrument_id}:{alias}" ────────
        vrows: list[Any] = sb.table("instrument_variant").select("*").execute().data
        variants = [InstrumentVariant.from_db(r) for r in vrows]

        vregistry: dict[str, InstrumentVariant] = {}
        for v in variants:
            iid = str(v.instrument_id)
            vregistry.setdefault(f"{iid}:{v.name.lower()}", v)
            for alias in v.aliases:
                vregistry.setdefault(f"{iid}:{alias.lower()}", v)

        _VARIANT_REGISTRY = vregistry
        logger.debug(f"Variant registry loaded: {len(_VARIANT_REGISTRY)} entries")

    except Exception as e:
        logger.warning(f"Could not load instruments from DB: {e}")
        _REGISTRY = {}
        _VARIANT_REGISTRY = {}

    return _REGISTRY


def _get_registry() -> dict[str, Instrument]:
    return _REGISTRY if _REGISTRY is not None else _build_registry()


def _get_variant_registry() -> dict[str, InstrumentVariant]:
    if _VARIANT_REGISTRY is None:
        _build_registry()
    return _VARIANT_REGISTRY or {}


def _exact_match(key: str, registry: dict) -> Instrument | None:
    return registry.get(key)


def _partial_match(key: str, registry: dict) -> Instrument | None:
    if not registry:
        return None
    query_words = {w for w in key.split() if not w.isdigit()}

    def score(reg_key: str) -> tuple[int, int]:
        reg_words = {w for w in reg_key.split() if not w.isdigit()}
        overlap = len(query_words & reg_words)
        return (overlap, -len(reg_key))  # higher overlap wins, shorter key breaks ties

    best_key = max(registry, key=score)
    best_overlap, _ = score(best_key)
    return registry[best_key] if best_overlap > 0 else None


def find_instrument_by_name(name: Optional[str], **kwargs: Any) -> Instrument | None:
    if not name:
        return None

    registry = _get_registry()
    if not registry:
        return None

    key = name.strip().lower()
    match = _exact_match(key, registry) or _partial_match(key, registry)
    if match is None:
        return None
    return match.model_copy(update=kwargs) if kwargs else match


def find_variant_for_instrument(
    instrument: Instrument, name: Optional[str]
) -> InstrumentVariant | None:
    """Return the InstrumentVariant that best matches *name* for a given instrument.

    Looks up by exact alias first, then falls back to a word-overlap heuristic
    scoped to variants of that instrument only.
    """
    if not name or instrument.id is None:
        return None

    vregistry = _get_variant_registry()
    if not vregistry:
        return None

    iid = str(instrument.id)
    key = f"{iid}:{name.strip().lower()}"

    if key in vregistry:
        return vregistry[key]

    # Partial: collect only variants for this instrument, then score by overlap
    scoped = {k: v for k, v in vregistry.items() if k.startswith(f"{iid}:")}
    if not scoped:
        return None

    query_words = {w for w in name.lower().split() if not w.isdigit()}

    def score(reg_key: str) -> int:
        alias_part = reg_key[len(iid) + 1:]
        reg_words = {w for w in alias_part.split() if not w.isdigit()}
        return len(query_words & reg_words)

    best_key = max(scoped, key=score)
    return scoped[best_key] if score(best_key) > 0 else None
