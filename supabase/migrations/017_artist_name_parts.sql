-- ============================================================
-- MIGRATION 017 — artist.given_name / artist.family_name
--
-- People are stored with separate first/last names so the app can sort
-- and index by family name while still showing "Ludwig van Beethoven".
-- `name` stays the natural-order display name; it is kept in sync by the
-- app (given_name + ' ' + family_name) for people. Ensembles and aliases
-- leave both columns NULL.
--
-- Backfill is deliberately conservative: only person/untyped names with
-- exactly one comma and no "&" / " and " ("Beethoven, Ludwig van") are
-- split. `name` is rewritten to natural order only when that doesn't
-- collide with another artist (uq_artist_name_ci). Everything else is
-- left for the in-app "Review artist names" screen.
-- ============================================================

SET search_path TO music, public;

ALTER TABLE artist ADD COLUMN IF NOT EXISTS given_name  TEXT;
ALTER TABLE artist ADD COLUMN IF NOT EXISTS family_name TEXT;

WITH parsed AS (
    SELECT id,
           btrim(split_part(name, ',', 1)) AS fam,
           btrim(split_part(name, ',', 2)) AS giv
    FROM artist
    WHERE (type IS NULL OR type = 'person')
      AND family_name IS NULL
      AND length(name) - length(replace(name, ',', '')) = 1
      AND name NOT LIKE '%&%'
      AND lower(name) NOT LIKE '% and %'
      AND btrim(split_part(name, ',', 1)) <> ''
      AND btrim(split_part(name, ',', 2)) <> ''
)
UPDATE artist a
SET given_name  = p.giv,
    family_name = p.fam,
    name = CASE
        WHEN NOT EXISTS (
            SELECT 1 FROM artist o
            WHERE o.id <> a.id AND lower(o.name) = lower(p.giv || ' ' || p.fam)
        ) THEN p.giv || ' ' || p.fam
        ELSE a.name
    END
FROM parsed p
WHERE a.id = p.id;
