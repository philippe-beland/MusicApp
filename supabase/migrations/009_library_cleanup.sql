-- ============================================================
-- MIGRATION 009 — Library schema cleanup
--
-- Changes:
--   - Drop work.genre, work.catalog_number (dupe), artist.genre
--     (genre is derivable by querying pieces; no FK needed)
--   - Create work_artist (many-to-many with role)
--   - Migrate work.artist_id → work_artist, then drop the column
--   - Create credit (structured personnel per piece)
-- ============================================================


-- ============================================================
-- STEP 1 — Drop redundant / stale columns
-- ============================================================

ALTER TABLE work   DROP COLUMN IF EXISTS genre;
ALTER TABLE work   DROP COLUMN IF EXISTS catalog_number;   -- typo dup of catalogue_number
ALTER TABLE artist DROP COLUMN IF EXISTS genre;


-- ============================================================
-- STEP 2 — work_artist (many-to-many)
-- ============================================================

CREATE TABLE work_artist (
  id          UUID  PRIMARY KEY DEFAULT uuid_generate_v4(),
  work_id     UUID  NOT NULL REFERENCES work(id)   ON DELETE CASCADE,
  artist_id   UUID  NOT NULL REFERENCES artist(id) ON DELETE CASCADE,
  role        TEXT  NOT NULL CHECK (role IN (
                      'composer',    -- author of the work
                      'lyricist',    -- text author
                      'arranger',    -- adaptation / orchestration
                      'performer',   -- primary credited performer
                      'conductor',   -- for orchestral recordings
                      'featured',    -- guest / featured artist
                      'other'
                    )),
  order_index INT   DEFAULT 0,      -- display order when multiple artists share a role
  UNIQUE (work_id, artist_id, role)
);

CREATE INDEX idx_work_artist_work   ON work_artist (work_id);
CREATE INDEX idx_work_artist_artist ON work_artist (artist_id);


-- ============================================================
-- STEP 3 — Migrate existing work.artist_id → work_artist
-- Assume prior artist = composer (the dominant use case here)
-- ============================================================

INSERT INTO work_artist (work_id, artist_id, role, order_index)
SELECT id, artist_id, 'composer', 0
FROM work
WHERE artist_id IS NOT NULL;

ALTER TABLE work DROP COLUMN IF EXISTS artist_id;


-- ============================================================
-- STEP 4 — credit (structured per-piece personnel)
-- ============================================================

CREATE TABLE credit (
  id            UUID  PRIMARY KEY DEFAULT uuid_generate_v4(),
  piece_id      UUID  NOT NULL REFERENCES piece(id)      ON DELETE CASCADE,
  artist_id     UUID  REFERENCES artist(id)              ON DELETE SET NULL,
  name          TEXT,           -- free text if artist has no DB entry
  role          TEXT  NOT NULL, -- 'lead guitar', 'producer', 'conductor', 'piano', …
  instrument_id UUID  REFERENCES instrument(id)          ON DELETE SET NULL,
  order_index   INT   DEFAULT 0
);

CREATE INDEX idx_credit_piece    ON credit (piece_id);
CREATE INDEX idx_credit_artist   ON credit (artist_id);
CREATE INDEX idx_credit_instrument ON credit (instrument_id);
