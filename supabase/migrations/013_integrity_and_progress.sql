-- ============================================================
-- MIGRATION 013 — Integrity constraints, audit columns, progress history
--
-- Changes:
--   1. Duplicate guards: artist name (case-insensitive), file.storage_url
--   2. piece.work_id: ON DELETE SET NULL -> RESTRICT (no more invisible orphan pieces)
--   3. created_at on work_artist / credit / genre; modified_at kept current by trigger
--   4. piece_progress: timestamped progress history
--        - the piece.listened / score_read / ... columns are KEPT and the app still uses them
--        - a trigger mirrors their changes into piece_progress, recording when each was set
--
-- Single-user app: no per-user columns or row-level security beyond the 010 pattern.
--
-- Everything runs in one transaction: it either applies completely or not at all.
-- ============================================================

BEGIN;

SET LOCAL search_path TO music, public;


-- ============================================================
-- STEP 0 — Preflight: fail early, with a readable message, if existing data
-- would violate the new unique indexes. Fix the rows it lists, then re-run.
-- ============================================================

DO $$
DECLARE
  dup_artists TEXT;
  dup_files   TEXT;
BEGIN
  SELECT string_agg(format('%s (x%s)', n, c), ', ') INTO dup_artists
  FROM (SELECT min(name) AS n, count(*) AS c FROM artist GROUP BY lower(name) HAVING count(*) > 1) d;

  SELECT string_agg(format('%s (x%s)', u, c), ', ') INTO dup_files
  FROM (SELECT storage_url AS u, count(*) AS c FROM file
        WHERE storage_url IS NOT NULL GROUP BY storage_url HAVING count(*) > 1) d;

  IF dup_artists IS NOT NULL THEN
    RAISE EXCEPTION 'Duplicate artist names (merge or rename first): %', dup_artists;
  END IF;
  IF dup_files IS NOT NULL THEN
    RAISE EXCEPTION 'Duplicate file storage_url values (delete the extra rows first): %', dup_files;
  END IF;
END $$;


-- ============================================================
-- STEP 1 — Duplicate guards
-- The import pipeline already looks artists up case-insensitively and skips
-- files whose storage_url exists; these make that check race-proof.
-- Two genuinely different artists with the same name must be told apart in the
-- name itself (e.g. "John Williams (guitarist)").
-- ============================================================

CREATE UNIQUE INDEX uq_artist_name_ci ON artist (lower(name));

CREATE UNIQUE INDEX uq_file_storage_url ON file (storage_url) WHERE storage_url IS NOT NULL;


-- ============================================================
-- STEP 2 — A work with pieces can no longer be deleted by accident
-- (delete or move its pieces first). Previously deleting a work set
-- piece.work_id to NULL and the pieces disappeared from the library.
-- ============================================================

ALTER TABLE piece DROP CONSTRAINT IF EXISTS piece_work_id_fkey;
ALTER TABLE piece ADD CONSTRAINT piece_work_id_fkey
  FOREIGN KEY (work_id) REFERENCES work(id) ON DELETE RESTRICT;

-- Orphans created before this migration are not fixed here; report them.
DO $$
DECLARE orphans INT;
BEGIN
  SELECT count(*) INTO orphans FROM piece WHERE work_id IS NULL;
  IF orphans > 0 THEN
    RAISE NOTICE '% piece(s) have no work and are invisible in the library — reattach or delete them.', orphans;
  END IF;
END $$;


-- ============================================================
-- STEP 3 — Audit columns
-- Existing rows in the three tables below get created_at = now().
-- ============================================================

ALTER TABLE work_artist ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT now();
ALTER TABLE credit      ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT now();
ALTER TABLE genre       ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ DEFAULT now();

CREATE OR REPLACE FUNCTION set_modified_at() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  NEW.modified_at := now();
  RETURN NEW;
END $$;

DO $$
DECLARE t TEXT;
BEGIN
  FOREACH t IN ARRAY ARRAY['artist', 'work', 'piece', 'file', 'section'] LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS trg_%1$s_modified_at ON %1$I', t);
    EXECUTE format(
      'CREATE TRIGGER trg_%1$s_modified_at BEFORE UPDATE ON %1$I
         FOR EACH ROW EXECUTE FUNCTION set_modified_at()', t);
  END LOOP;
END $$;


-- ============================================================
-- STEP 4 — piece_progress
-- One row per (piece, status) while the status is on; completed_at records when
-- it was set. Dropping a status deletes its row. This is what "recently
-- listened", streaks and progress-over-time will read.
-- ============================================================

CREATE TABLE piece_progress (
  piece_id     UUID        NOT NULL REFERENCES piece(id) ON DELETE CASCADE,
  status       TEXT        NOT NULL CHECK (status IN (
                             'listened', 'score_read', 'transcribed', 'analyzed', 'played'
                           )),
  completed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (piece_id, status)
);

CREATE INDEX idx_piece_progress_recent ON piece_progress (status, completed_at DESC);

alter table piece_progress enable row level security;

drop policy if exists "Allow all on piece_progress" on piece_progress;
create policy "Allow all on piece_progress"
    on piece_progress for all using (true) with check (true);

grant all on piece_progress to anon, authenticated;


-- Mirror changes of the legacy piece flags into piece_progress.

CREATE OR REPLACE FUNCTION set_piece_progress(p_piece UUID, p_status TEXT, p_on BOOLEAN)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF p_on THEN
    INSERT INTO piece_progress (piece_id, status) VALUES (p_piece, p_status)
    ON CONFLICT DO NOTHING;
  ELSE
    DELETE FROM piece_progress WHERE piece_id = p_piece AND status = p_status;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION sync_piece_progress() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.listened    IS DISTINCT FROM OLD.listened    THEN PERFORM set_piece_progress(NEW.id, 'listened',    COALESCE(NEW.listened, false));    END IF;
  IF NEW.score_read  IS DISTINCT FROM OLD.score_read  THEN PERFORM set_piece_progress(NEW.id, 'score_read',  COALESCE(NEW.score_read, false));  END IF;
  IF NEW.transcribed IS DISTINCT FROM OLD.transcribed THEN PERFORM set_piece_progress(NEW.id, 'transcribed', COALESCE(NEW.transcribed, false)); END IF;
  IF NEW.analyzed    IS DISTINCT FROM OLD.analyzed    THEN PERFORM set_piece_progress(NEW.id, 'analyzed',    COALESCE(NEW.analyzed, false));    END IF;
  IF NEW.played      IS DISTINCT FROM OLD.played      THEN PERFORM set_piece_progress(NEW.id, 'played',      COALESCE(NEW.played, false));      END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_piece_sync_progress ON piece;
CREATE TRIGGER trg_piece_sync_progress
  AFTER UPDATE OF listened, score_read, transcribed, analyzed, played ON piece
  FOR EACH ROW EXECUTE FUNCTION sync_piece_progress();


-- Backfill from the existing flags. The true timestamps are unknown; the piece's
-- last modification is the best available approximation.

INSERT INTO piece_progress (piece_id, status, completed_at)
SELECT p.id, s.status, COALESCE(p.modified_at, now())
FROM piece p
CROSS JOIN LATERAL (VALUES
  ('listened',    p.listened),
  ('score_read',  p.score_read),
  ('transcribed', p.transcribed),
  ('analyzed',    p.analyzed),
  ('played',      p.played)
) AS s(status, is_on)
WHERE s.is_on IS TRUE
ON CONFLICT DO NOTHING;

COMMIT;
