"""
db/client.py — Supabase client and generic DB helpers.
"""

import logging
import os
import sys

from supabase import Client, ClientOptions, create_client

logger = logging.getLogger(__name__)

# All library/analysis tables live in the `music` Postgres schema
# (the Swift app uses the same one; `discover` holds the Discover tables).
DB_SCHEMA = "music"


def get_supabase() -> Client:
    url = os.environ.get("SUPABASE_URL")
    key = os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("ERROR: SUPABASE_URL and SUPABASE_KEY must be set in .env")
    return create_client(url, key, options=ClientOptions(schema=DB_SCHEMA))


def upsert_one(sb: Client, table: str, data: dict, conflict_column: str) -> dict:
    """Insert or return existing row, matching on conflict_column value."""
    existing = (
        sb.table(table)
        .select("*")
        .eq(conflict_column, data[conflict_column])
        .limit(1)
        .execute()
    )
    if existing.data:
        logger.info(f"  [skip] {table} already exists: {data[conflict_column]}")
        return existing.data[0]
    result = sb.table(table).insert(data).execute()
    logger.info(f"  [ok]   {table} inserted: {data[conflict_column]}")
    return result.data[0]


def insert_one(sb: Client, table: str, data: dict) -> dict:
    result = sb.table(table).insert(data).execute()
    logger.info(f"  [ok]   {table} inserted")
    return result.data[0]
