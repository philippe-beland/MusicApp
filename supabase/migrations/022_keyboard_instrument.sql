-- ============================================================
-- MIGRATION 022 — Generic "Keyboard" instrument
--
-- Symptom: a file whose instrument is "Keyboard" / "Keyboards" imports with no
-- instrument (white tint). "Keyboards" is an instrument *family*; no instrument was
-- called Keyboard, so the import lookup (name + aliases) found nothing.
--
-- Mirrors "Guitar" in the "Guitars" family: one generic instrument for parts that can be
-- piano, synth, organ, strings patches… (e.g. prog rock keyboard stacks).
-- Plural handling ("Guitars" → "Guitar") is done in code (ImportService.findInstrumentId).
-- Safe to run more than once.
-- ============================================================

BEGIN;

INSERT INTO music.instrument (name, instrument_family_id, transposition, aliases)
SELECT
  'Keyboard',
  (SELECT id FROM music.instrument_family WHERE name = 'Keyboards'),
  NULL,
  ARRAY['keyboards', 'keys', 'kbd', 'kbds']
ON CONFLICT (name) DO UPDATE
  SET aliases = EXCLUDED.aliases;

COMMIT;
