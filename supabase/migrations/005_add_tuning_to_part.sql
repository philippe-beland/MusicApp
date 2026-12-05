-- ============================================================
-- MIGRATION 005 — SubPart system
--
-- Philosophy:
--   Part    = instrument group at Work level (global instrumentation)
--   SubPart = concrete track at Piece level (actual grid row)
--
-- Changes:
--   - DROP piece_part (redundant — sub_part has piece_id)
--   - CREATE sub_part
--   - part_section now references sub_part instead of part
--   - tuning_id moves from part to sub_part
--   - processing added to sub_part
-- ============================================================


-- ============================================================
-- STEP 1 — Drop piece_part (replaced by sub_part.piece_id)
-- ============================================================

DROP TABLE IF EXISTS piece_part CASCADE;


-- ============================================================
-- STEP 2 — Restructure part → Work-level only
-- piece_id, musicxml_part_id, order_index, staff_count, tuning_id
-- all move to sub_part. part now carries only work-level identity.
-- ============================================================

ALTER TABLE part DROP COLUMN IF EXISTS tuning_id;
ALTER TABLE part DROP COLUMN IF EXISTS role_label;
ALTER TABLE part DROP COLUMN IF EXISTS musicxml_part_id;
ALTER TABLE part DROP COLUMN IF EXISTS order_index;
ALTER TABLE part DROP COLUMN IF EXISTS staff_count;
ALTER TABLE part DROP COLUMN IF EXISTS piece_id CASCADE;
ALTER TABLE part ADD COLUMN work_id UUID REFERENCES work(id) ON DELETE CASCADE;


-- ============================================================
-- STEP 3 — Create sub_part
-- The actual grid row — always belongs to a specific Piece
-- Groups under a Part (Work-level instrument group)
--
-- Pipeline when adding an instrument to a Piece:
--   Case A: Part already exists in Work → create SubPart only
--   Case B: Part missing in Work → create Part first, then SubPart
-- ============================================================

CREATE TABLE sub_part (
  id            UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),

  -- Parent group (Work level)
  part_id       UUID        NOT NULL REFERENCES part(id)  ON DELETE CASCADE,

  -- Piece this SubPart belongs to
  piece_id      UUID        NOT NULL REFERENCES piece(id) ON DELETE CASCADE,

  -- Display name — free, analyst decides granularity
  -- e.g. 'Guitar 1', 'Violin I.1', 'Alto Sax 1.1', 'Drums'
  name          TEXT,

  -- Tuning (guitars, bass, strings — null if not applicable)
  tuning_id     UUID        REFERENCES tuning(id) ON DELETE SET NULL,

  -- Signal processing / tone (primarily for guitars)
  -- Follows Hal Leonard convention: one processing per SubPart
  processing    TEXT        CHECK (processing IN (
                              'clean',
                              'distorted',
                              'overdrive',
                              'acoustic',
                              'muted',
                              'palm_mute',
                              'harmonics',
                              'other'
                            )),

  order_index      INT         DEFAULT 0,
  notes            TEXT,

  -- MusicXML / Guitar Pro import tracking
  musicxml_part_id TEXT,
  staff_count      INT         DEFAULT 1
);


-- ============================================================
-- STEP 4 — Update part_section to reference sub_part
-- ============================================================

ALTER TABLE part_section
  DROP COLUMN IF EXISTS part_id;

ALTER TABLE part_section
  ADD COLUMN sub_part_id UUID NOT NULL REFERENCES sub_part(id) ON DELETE CASCADE;


-- ============================================================
-- STEP 5 — Indexes
-- ============================================================

-- sub_part
CREATE INDEX idx_sub_part_part    ON sub_part (part_id);
CREATE INDEX idx_sub_part_piece   ON sub_part (piece_id);
CREATE INDEX idx_sub_part_tuning  ON sub_part (tuning_id);

-- part_section
CREATE INDEX idx_ps_sub_part ON part_section (sub_part_id);


-- ============================================================
-- STEP 6 — Helper: create a SubPart with Part auto-creation
-- Ensures Part exists in Work before creating SubPart in Piece
--
-- Usage:
--   SELECT create_sub_part(
--     p_piece_id    := 'uuid',
--     p_part_name   := 'Guitars',
--     p_sub_part_name := 'Guitar 1',
--     p_tuning_id   := 'uuid-or-null',
--     p_processing  := 'distorted'
--   );
-- ============================================================

CREATE OR REPLACE FUNCTION create_sub_part(
  p_piece_id      UUID,
  p_part_name     TEXT,
  p_sub_part_name TEXT,
  p_tuning_id     UUID    DEFAULT NULL,
  p_processing    TEXT    DEFAULT NULL
)
RETURNS UUID AS $$
DECLARE
  v_work_id   UUID;
  v_part_id   UUID;
  v_sub_part_id UUID;
BEGIN
  -- Get work_id from piece
  SELECT work_id INTO v_work_id
  FROM piece WHERE id = p_piece_id;

  -- Find or create Part in Work
  SELECT id INTO v_part_id
  FROM part
  WHERE work_id = v_work_id
    AND name ILIKE p_part_name
  LIMIT 1;

  IF v_part_id IS NULL THEN
    INSERT INTO part (work_id, name)
    VALUES (v_work_id, p_part_name)
    RETURNING id INTO v_part_id;
  END IF;

  -- Create SubPart in Piece
  INSERT INTO sub_part (part_id, piece_id, name, tuning_id, processing)
  VALUES (v_part_id, p_piece_id, p_sub_part_name, p_tuning_id, p_processing)
  RETURNING id INTO v_sub_part_id;

  RETURN v_sub_part_id;
END;
$$ LANGUAGE plpgsql;
