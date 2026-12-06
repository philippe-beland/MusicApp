-- ============================================================
-- MIGRATION 014 — Re-run the file.instrument_id backfill
--
-- Migration 012 filled instrument_id for the score PDFs that existed at the time.
-- PDFs imported afterwards (for example the "… - Guitar.pdf" files of 2026-12-05)
-- were stored with instrument_id = NULL, so their tiles lost the instrument name
-- and colour in the app.
--
-- Same rule as 012, but only for files that still have no instrument: take the last
-- " - "-separated segment of the stored filename (underscores were spaces) and match it
-- exactly, case-insensitively, against instrument names and aliases.
-- Safe to run more than once. Full-score PDFs named "… - Score" and files with no
-- instrument in their name stay NULL.
-- ============================================================

BEGIN;

SET LOCAL search_path TO music, public;

WITH seg AS (
  SELECT f.id,
         replace((regexp_match(f.storage_url, '_-_([^/]*?)\.[A-Za-z0-9]+$'))[1], '_', ' ') AS raw
  FROM file f
  WHERE f.source_type = 'pdf_score' AND f.instrument_id IS NULL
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

COMMIT;
