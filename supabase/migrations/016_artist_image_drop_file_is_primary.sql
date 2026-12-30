-- ============================================================
-- MIGRATION 016 — artist.image_url, drop file.is_primary
--
-- 1. artist.image_url: a photo for artists, stored on Bunny like
--    work.artwork_url. NULL means "no photo" (the app shows initials).
--
-- 2. file.is_primary is dropped. It only ever drove a "Primary" tag in
--    the file list; nothing chose a file by it. The app and the Python
--    ingestion service no longer read or write it.
--
-- Safe to run before or after deploying the matching app build: the app
-- tolerates a missing image_url (photos just can't be saved yet) and no
-- longer sends is_primary.
-- ============================================================

SET search_path TO music, public;

ALTER TABLE artist ADD COLUMN IF NOT EXISTS image_url TEXT;

ALTER TABLE file DROP COLUMN IF EXISTS is_primary;
