-- ============================================================
-- MIGRATION 019 — universes and leitmotif tagging
--
-- Film-score analysis: tag the leitmotifs that play in each piece.
--
--   universe          a film series, game, opera or single score that owns leitmotifs
--   work.universe_id  one universe per work (pieces inherit it)
--   musical_pattern    a leitmotif is a pattern with pattern_type =
--                      'leitmotiv'; it gains universe_id, associated_with
--                      and canonical_key
--   piece_leitmotif    one OCCURRENCE of a leitmotif in a piece, positioned
--                      by audio time (and optionally measures), with its own
--                      key, variation, instrumentation and comments
--
-- No new enum catalogs: occurrences reuse transformation_type, part_role
-- and narrative_function.
-- ============================================================

SET search_path TO music, public;

-- ---- universe ---------------------------------------------------------

CREATE TABLE universe (
  id           UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  name         TEXT         NOT NULL,
  description  TEXT,
  artwork_url  TEXT,
  notes        TEXT,
  created_at   TIMESTAMPTZ  DEFAULT now()
);

CREATE UNIQUE INDEX universe_name_key ON universe (lower(name));

-- ---- work.universe_id -------------------------------------------------

ALTER TABLE work ADD COLUMN IF NOT EXISTS universe_id UUID;
ALTER TABLE work ADD CONSTRAINT work_universe_id_fkey
  FOREIGN KEY (universe_id) REFERENCES universe(id) ON DELETE SET NULL;
CREATE INDEX work_universe_id_idx ON work (universe_id);

-- ---- musical_pattern: leitmotif fields ---------------------------------

ALTER TABLE musical_pattern ADD COLUMN IF NOT EXISTS universe_id UUID;
ALTER TABLE musical_pattern ADD CONSTRAINT musical_pattern_universe_id_fkey
  FOREIGN KEY (universe_id) REFERENCES universe(id) ON DELETE SET NULL;
CREATE INDEX musical_pattern_universe_id_idx ON musical_pattern (universe_id);

-- What the motif stands for: a character, place, idea ('Darth Vader', 'The Shire').
ALTER TABLE musical_pattern ADD COLUMN IF NOT EXISTS associated_with TEXT;
-- Key of the reference statement, when there is one ('G minor').
ALTER TABLE musical_pattern ADD COLUMN IF NOT EXISTS canonical_key TEXT;

-- ---- piece_leitmotif ---------------------------------------------------

CREATE TABLE piece_leitmotif (
  id                    UUID         PRIMARY KEY DEFAULT gen_random_uuid(),

  piece_id              UUID         NOT NULL REFERENCES piece(id) ON DELETE CASCADE,
  -- A leitmotif with tagged occurrences can't be deleted until they are removed.
  pattern_id            UUID         NOT NULL REFERENCES musical_pattern(id) ON DELETE RESTRICT,

  -- Position: audio time first (film cues are usually audio-only), measures optional.
  start_time_ms         INT,
  end_time_ms           INT,
  start_measure         INT,
  end_measure           INT,

  key_signature         TEXT,        -- 'F minor'
  modal_flavor          TEXT,        -- 'dorian'

  -- How this statement relates to the canonical form; NULL = canonical form.
  transformation_type   TEXT         REFERENCES transformation_type(code) ON UPDATE CASCADE ON DELETE RESTRICT,
  variation_label       TEXT,        -- 'slow, solo horn, minor'

  instrumentation       TEXT,        -- 'solo horn over strings'
  instrument_id         UUID         REFERENCES instrument(id) ON DELETE SET NULL,
  role                  TEXT         REFERENCES part_role(code) ON UPDATE CASCADE ON DELETE RESTRICT,
  narrative_function    TEXT         REFERENCES narrative_function(code) ON UPDATE CASCADE ON DELETE RESTRICT,

  dramatic_context      TEXT,        -- what is on screen: 'Vader enters'
  is_first_statement    BOOLEAN      NOT NULL DEFAULT false,
  confidence            REAL         NOT NULL DEFAULT 1.0 CHECK (confidence BETWEEN 0 AND 1),
  notes                 TEXT,
  order_index           INT,

  created_at            TIMESTAMPTZ  DEFAULT now(),

  CONSTRAINT piece_leitmotif_time_order CHECK (
    start_time_ms IS NULL OR end_time_ms IS NULL OR end_time_ms >= start_time_ms
  ),
  CONSTRAINT piece_leitmotif_measure_order CHECK (
    start_measure IS NULL OR end_measure IS NULL OR end_measure >= start_measure
  )
);

CREATE INDEX piece_leitmotif_piece_id_idx   ON piece_leitmotif (piece_id);
CREATE INDEX piece_leitmotif_pattern_id_idx ON piece_leitmotif (pattern_id);

-- ---- Row-level security (permissive, single-user app; see 010) ---------
-- musical_pattern had no policy before; the app reads and writes it from here on.

alter table universe enable row level security;
drop policy if exists "Allow all on universe" on universe;
create policy "Allow all on universe"
    on universe for all using (true) with check (true);
grant all on universe to anon, authenticated;

alter table piece_leitmotif enable row level security;
drop policy if exists "Allow all on piece_leitmotif" on piece_leitmotif;
create policy "Allow all on piece_leitmotif"
    on piece_leitmotif for all using (true) with check (true);
grant all on piece_leitmotif to anon, authenticated;

alter table musical_pattern enable row level security;
drop policy if exists "Allow all on musical_pattern" on musical_pattern;
create policy "Allow all on musical_pattern"
    on musical_pattern for all using (true) with check (true);
grant all on musical_pattern to anon, authenticated;
