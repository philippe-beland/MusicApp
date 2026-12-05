-- ============================================================
-- MIGRATION 006 — Instrument variants
--
-- Philosophy:
--   instrument         = the abstract instrument concept
--                        e.g. "Guitar", "Piano", "Double Bass"
--   instrument_variant = the physical/technical implementation
--                        e.g. "acoustic", "electric", "7-string",
--                             "grand", "upright", "fretless"
--
-- Changes:
--   - Merge Electric/Acoustic/Classical Guitar → Guitar
--   - Add instrument_variant table + seed
--   - tuning.instrument_family_id → tuning.instrument_id
--   - sub_part gets instrument_variant_id
-- ============================================================


-- ============================================================
-- STEP 1 — Consolidate guitar variants into one "Guitar" row
-- ============================================================

-- Merge all guitar aliases onto a single canonical row.
-- Any FKs pointing to the old rows should already be absent
-- at this stage (no production data).
DELETE FROM instrument WHERE name IN ('Acoustic Guitar', 'Electric Guitar', 'Classical Guitar');

-- Insert (or update) the canonical Guitar instrument.
INSERT INTO instrument (name, instrument_family_id, transposition, aliases)
SELECT
  'Guitar',
  (SELECT id FROM instrument_family WHERE name = 'Guitars'),
  NULL,
  ARRAY[
    'acoustic guitar', 'electric guitar', 'classical guitar',
    'acoustic gtr', 'electric gtr', 'classical gtr',
    'folk guitar', 'steel guitar', 'nylon guitar', 'spanish guitar',
    'lead guitar', 'rhythm guitar', 'gtr', 'guitar'
  ]
ON CONFLICT (name) DO UPDATE
  SET aliases = EXCLUDED.aliases;


-- ============================================================
-- STEP 2 — Create instrument_variant
-- ============================================================

CREATE TABLE instrument_variant (
  id            UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),
  instrument_id UUID    NOT NULL REFERENCES instrument(id) ON DELETE CASCADE,
  name          TEXT    NOT NULL,
  aliases       TEXT[]  DEFAULT ARRAY[]::TEXT[],
  UNIQUE (instrument_id, name)
);

CREATE INDEX idx_variant_instrument ON instrument_variant (instrument_id);


-- ============================================================
-- STEP 3 — Seed instrument variants
-- ============================================================

WITH instruments AS (
  SELECT name, id FROM instrument
)
INSERT INTO instrument_variant (instrument_id, name, aliases)
SELECT (SELECT id FROM instruments WHERE name = instrument), variant, aliases
FROM (VALUES
  -- Guitar variants
  ('Guitar', 'Acoustic',      ARRAY['acoustic guitar', 'acoustic gtr', 'folk guitar', 'steel guitar']),
  ('Guitar', 'Electric',      ARRAY['electric guitar', 'electric gtr', 'lead guitar', 'rhythm guitar']),
  ('Guitar', 'Classical',     ARRAY['classical guitar', 'classical gtr', 'nylon guitar', 'spanish guitar']),
  ('Guitar', '7-string',      ARRAY['7 string', '7string']),
  ('Guitar', '8-string',      ARRAY['8 string', '8string']),
  ('Guitar', '12-string',     ARRAY['12 string', '12string']),
  ('Guitar', 'Lap Steel',     ARRAY['lap steel', 'pedal steel']),
  ('Guitar', 'Resonator',     ARRAY['dobro', 'resonator guitar']),

  -- Bass Guitar variants
  ('Bass Guitar', '4-string',  ARRAY['4 string bass', 'bass']),
  ('Bass Guitar', '5-string',  ARRAY['5 string bass', 'bass 5']),
  ('Bass Guitar', '6-string',  ARRAY['6 string bass', 'bass 6']),
  ('Bass Guitar', 'Fretless',  ARRAY['fretless bass']),
  ('Bass Guitar', 'Acoustic',  ARRAY['acoustic bass', 'upright electric']),

  -- Piano variants
  ('Piano', 'Grand',           ARRAY['grand piano', 'concert grand']),
  ('Piano', 'Upright',         ARRAY['upright piano', 'vertical piano']),
  ('Piano', 'Digital',         ARRAY['digital piano', 'electric piano', 'stage piano', 'Rhodes', 'Wurlitzer']),
  ('Piano', 'Prepared',        ARRAY['prepared piano']),

  -- Double Bass variants
  ('Double Bass', 'Standard',        ARRAY[]::TEXT[]),
  ('Double Bass', '5-string',        ARRAY['5 string bass', 'extended range bass']),
  ('Double Bass', 'Piccolo',         ARRAY['piccolo bass', 'soprano bass'])

) AS t(instrument, variant, aliases);


-- ============================================================
-- STEP 4 — Swap tuning.instrument_family_id → instrument_id
-- ============================================================

ALTER TABLE tuning DROP COLUMN IF EXISTS instrument_family_id;
ALTER TABLE tuning ADD COLUMN instrument_id UUID REFERENCES instrument(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_tuning_instrument ON tuning (instrument_id);

-- Re-link tunings to their instrument
UPDATE tuning SET instrument_id = (SELECT id FROM instrument WHERE name = 'Guitar')
  WHERE name IN (
    'E standard', 'Eb standard', 'D standard', 'C# standard', 'C standard',
    'Drop D', 'Drop C', 'Drop B', 'Drop A',
    'Open G', 'Open D', 'Open E', 'Open A',
    'DADGAD', 'Double Drop D', 'Custom'
  );

UPDATE tuning SET instrument_id = (SELECT id FROM instrument WHERE name = 'Bass Guitar')
  WHERE name IN ('Bass standard', 'Bass Eb', 'Bass Drop D', 'Bass 5-string');


-- ============================================================
-- STEP 5 — Add instrument_variant_id to sub_part
-- ============================================================

ALTER TABLE sub_part
  ADD COLUMN instrument_variant_id UUID REFERENCES instrument_variant(id) ON DELETE SET NULL;

CREATE INDEX idx_sub_part_variant ON sub_part (instrument_variant_id);
