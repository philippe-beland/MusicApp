"""
Verify that the Python enums, the Swift enums and the database catalog tables agree.

    just check-enums

Python vs Swift is always checked (offline). The database check runs when
SUPABASE_URL / SUPABASE_KEY are set (e.g. in .env). Exits non-zero on any mismatch.
"""

import re
import sys
from pathlib import Path

from dotenv import load_dotenv

REPO_ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from src.core.catalog import CATALOGS, DB_ONLY_CATALOGS  # noqa: E402


def swift_enum_values(path: Path, name: str) -> list[str]:
    """Raw values of `enum <name>` in a Swift file (explicit `= "raw"` or the case name)."""
    text = path.read_text()
    match = re.search(rf"\benum\s+{name}\b[^{{]*\{{", text)
    if not match:
        raise ValueError(f"enum {name} not found in {path}")
    depth, i = 1, match.end()
    while depth:
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        i += 1
    body = text[match.end() : i - 1]

    values = []
    for line in body.splitlines():
        line = line.split("//")[0].strip()
        if not line.startswith("case "):
            continue
        for item in line[len("case "):].split(","):
            item = item.strip()
            if not item:
                continue
            m = re.match(r'(\w+)\s*(?:=\s*"([^"]+)")?$', item)
            if m:
                values.append(m.group(2) or m.group(1))
    return values


def db_catalog_values(sb, table: str) -> list[str]:
    rows = sb.table(table).select("code").order("sort_order").execute().data
    return [r["code"] for r in rows]  # type: ignore[index]


def main() -> int:
    load_dotenv()
    import os

    sb = None
    if os.environ.get("SUPABASE_URL") and os.environ.get("SUPABASE_KEY"):
        from db.client import get_supabase

        sb = get_supabase()
    else:
        print("note: SUPABASE_URL/SUPABASE_KEY not set — skipping database check\n")

    failures = 0

    def compare(label: str, a_name: str, a: list[str], b_name: str, b: list[str]) -> None:
        nonlocal failures
        if set(a) == set(b):
            return
        failures += 1
        print(f"✗ {label}")
        if set(a) - set(b):
            print(f"    only in {a_name}: {sorted(set(a) - set(b))}")
        if set(b) - set(a):
            print(f"    only in {b_name}: {sorted(set(b) - set(a))}")

    for c in CATALOGS:
        py = [m.value for m in c.python_enum]
        swift = swift_enum_values(REPO_ROOT / c.swift_file, c.swift_enum)
        compare(c.table, "Python", py, "Swift", swift)
        if sb:
            compare(c.table, "Python", py, "DB", db_catalog_values(sb, c.table))

    if sb:
        for table, expected in DB_ONLY_CATALOGS.items():
            compare(table, "code registry", expected, "DB", db_catalog_values(sb, table))

    total = len(CATALOGS) + (len(DB_ONLY_CATALOGS) if sb else 0)
    if failures:
        print(f"\n{failures} of {total} catalogs out of sync")
        return 1
    print(f"✓ {total} catalogs in sync" + ("" if sb else " (Python ↔ Swift only)"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
