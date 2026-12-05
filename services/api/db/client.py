"""
db/client.py — Supabase client factory (pinned to the `music` schema).
"""

import os
import sys

from supabase import Client, ClientOptions, create_client

# All library/analysis tables live in the `music` Postgres schema
# (the Swift app uses the same one; `discover` holds the Discover tables).
DB_SCHEMA = "music"


def get_supabase() -> Client:
    url = os.environ.get("SUPABASE_URL")
    key = os.environ.get("SUPABASE_KEY")
    if not url or not key:
        sys.exit("ERROR: SUPABASE_URL and SUPABASE_KEY must be set in .env")
    return create_client(url, key, options=ClientOptions(schema=DB_SCHEMA))
