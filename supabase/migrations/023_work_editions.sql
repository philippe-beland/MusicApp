-- ============================================================
-- MIGRATION 023 — work editions
--
-- A work can exist as several releases (commercial album, complete
-- cues, expanded set...). Each edition owns its pieces, because
-- leitmotif and section timestamps follow each recording's audio.
--
--   edition_type   enum catalog (album, complete_score, ...)
--   work_edition   one row per edition of a work
--   piece.edition_id  NOT NULL; (edition_id, work_id) is a composite
--                  FK so a piece and its edition can't disagree
--   piece_link     loose link between pieces (album track <-> cue)
--
-- Existing works get one backfilled edition: 'album' for
-- album/soundtrack works, 'standard' for everything else.
-- ============================================================

BEGIN;

SET LOCAL search_path TO music, public;

-- ---- edition_type catalog ---------------------------------------------

CREATE TABLE edition_type (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO edition_type (code, label, sort_order) VALUES
  ('album', 'Album', 0),
  ('complete_score', 'Complete cues', 1),
  ('expanded', 'Expanded / deluxe', 2),
  ('standard', 'Standard', 3),
  ('live', 'Live', 4),
  ('demos', 'Demos & sketches', 5),
  ('other', 'Other', 6);

ALTER TABLE edition_type ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow all on edition_type" ON edition_type;
CREATE POLICY "Allow all on edition_type"
  ON edition_type FOR ALL USING (true) WITH CHECK (true);
GRANT ALL ON edition_type TO anon, authenticated;

-- ---- work_edition ------------------------------------------------------

CREATE TABLE work_edition (
  id            UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  work_id       UUID         NOT NULL REFERENCES work(id) ON DELETE CASCADE,
  edition_type  TEXT         NOT NULL REFERENCES edition_type(code) ON UPDATE CASCADE ON DELETE RESTRICT,
  subtitle      TEXT,        -- tells apart editions of the same type: '2021 Intrada 3CD'
  sort_order    INT          NOT NULL DEFAULT 0,

  -- Optional overrides of the work's values.
  release_date  DATE,
  record_label  TEXT,
  catalog_number TEXT,
  artwork_url   TEXT,

  spotify_id    TEXT,
  qobuz_id      TEXT,
  mbid          TEXT,
  notes         TEXT,

  created_at    TIMESTAMPTZ  DEFAULT now(),
  modified_at   TIMESTAMPTZ  DEFAULT now(),

  CONSTRAINT work_edition_id_work_id_key UNIQUE (id, work_id)
);

CREATE UNIQUE INDEX work_edition_identity_key
  ON work_edition (work_id, edition_type, coalesce(lower(subtitle), ''));
CREATE INDEX work_edition_work_id_idx ON work_edition (work_id);

-- Same definition as migration 013; repeated so this migration doesn't depend on it having run.
CREATE OR REPLACE FUNCTION set_modified_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.modified_at := now();
  RETURN NEW;
END $$;

CREATE TRIGGER trg_work_edition_modified_at
  BEFORE UPDATE ON work_edition
  FOR EACH ROW EXECUTE FUNCTION set_modified_at();

ALTER TABLE work_edition ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow all on work_edition" ON work_edition;
CREATE POLICY "Allow all on work_edition"
  ON work_edition FOR ALL USING (true) WITH CHECK (true);
GRANT ALL ON work_edition TO anon, authenticated;

-- ---- backfill: one edition per existing work ----------------------------

INSERT INTO work_edition (work_id, edition_type)
SELECT id,
       CASE WHEN work_type IN ('album', 'soundtrack') THEN 'album' ELSE 'standard' END
FROM work;

-- ---- piece.edition_id ----------------------------------------------------

ALTER TABLE piece ADD COLUMN edition_id UUID;

UPDATE piece p
SET edition_id = e.id
FROM work_edition e
WHERE e.work_id = p.work_id;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM piece WHERE edition_id IS NULL) THEN
    RAISE EXCEPTION 'Migration 023: pieces without a work cannot be given an edition; fix or delete them first';
  END IF;
END $$;

ALTER TABLE piece ALTER COLUMN edition_id SET NOT NULL;
ALTER TABLE piece ALTER COLUMN work_id SET NOT NULL;

ALTER TABLE piece ADD CONSTRAINT piece_edition_work_fkey
  FOREIGN KEY (edition_id, work_id) REFERENCES work_edition (id, work_id) ON DELETE RESTRICT;
CREATE INDEX piece_edition_id_idx ON piece (edition_id);

-- ---- piece_link ----------------------------------------------------------

CREATE TABLE piece_link (
  id                UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  piece_id          UUID         NOT NULL REFERENCES piece(id) ON DELETE CASCADE,
  related_piece_id  UUID         NOT NULL REFERENCES piece(id) ON DELETE CASCADE,
  note              TEXT,        -- 'cues 2M3 + 2M4, trimmed'
  created_at        TIMESTAMPTZ  DEFAULT now(),
  CONSTRAINT piece_link_distinct CHECK (piece_id <> related_piece_id),
  CONSTRAINT piece_link_pair_key UNIQUE (piece_id, related_piece_id)
);

CREATE INDEX piece_link_piece_id_idx ON piece_link (piece_id);
CREATE INDEX piece_link_related_piece_id_idx ON piece_link (related_piece_id);

ALTER TABLE piece_link ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow all on piece_link" ON piece_link;
CREATE POLICY "Allow all on piece_link"
  ON piece_link FOR ALL USING (true) WITH CHECK (true);
GRANT ALL ON piece_link TO anon, authenticated;

COMMIT;
