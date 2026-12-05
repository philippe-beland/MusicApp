-- ============================================================
-- MIGRATION 012 — file.instrument_id
--
-- The instrument of a score PDF (Guitar, Bass, Drums, …) used to exist
-- only inside the uploaded filename; Python never stored it and Swift
-- re-derived it with its own, different parsing rules. It is now a
-- real column, written by the ingestion service and read by the app.
--
-- Backfill: for existing files, take the last " - "-separated segment of
-- the stored filename (underscores were spaces) and match it exactly,
-- case-insensitively, against instrument names and aliases.
-- Files with no match (e.g. full-score PDFs named "… - Score") stay NULL.
-- ============================================================

SET search_path TO music, public;

ALTER TABLE file
  ADD COLUMN instrument_id UUID REFERENCES instrument(id) ON DELETE SET NULL;

CREATE INDEX idx_file_instrument ON file (instrument_id);

WITH seg AS (
  SELECT f.id,
         replace((regexp_match(f.storage_url, '_-_([^/]*?)\.[A-Za-z0-9]+$'))[1], '_', ' ') AS raw
  FROM file f
  WHERE f.source_type = 'pdf_score'
), last_seg AS (
  SELECT id,
         trim((string_to_array(raw, ' - '))[cardinality(string_to_array(raw, ' - '))]) AS name
  FROM seg
  WHERE raw IS NOT NULL
)
UPDATE file f
SET instrument_id = m.instrument_id
FROM (
  SELECT l.id, (
    SELECT i.id FROM instrument i
    WHERE lower(i.name) = lower(l.name)
       OR lower(l.name) = ANY (SELECT lower(a) FROM unnest(i.aliases) a)
    ORDER BY (lower(i.name) = lower(l.name)) DESC
    LIMIT 1
  ) AS instrument_id
  FROM last_seg l
) m
WHERE f.id = m.id AND m.instrument_id IS NOT NULL;
