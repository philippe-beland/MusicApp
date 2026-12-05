-- ============================================================
-- MIGRATION 002 — Analysis schema restructure
--
-- Changes:
--   - DROP idea_relation
--   - DROP idea_instrumentation
--   - DROP musical_idea → replaced by part_section
--   - DROP musical_archetype → replaced by musical_pattern
--   - CREATE musical_pattern
--   - CREATE part_section
-- ============================================================


-- ============================================================
-- STEP 1 — Drop old tables (order matters for FK constraints)
-- ============================================================

DROP TABLE IF EXISTS idea_instrumentation  CASCADE;
DROP TABLE IF EXISTS idea_relation         CASCADE;
DROP TABLE IF EXISTS chord_annotation      CASCADE;  -- recreated below with new FK
DROP TABLE IF EXISTS musical_idea          CASCADE;
DROP TABLE IF EXISTS musical_archetype     CASCADE;


-- ============================================================
-- STEP 2 — Musical Pattern (replaces musical_archetype)
-- Cross-piece, cross-work, cross-artist
-- Represents the canonical abstract form of a recurring pattern
-- ============================================================

CREATE TABLE musical_pattern (
  id                      UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),

  name                    TEXT        NOT NULL,   -- 'Enter Sandman main riff', 'Fate motif'
  pattern_type            TEXT        CHECK (pattern_type IN (
                                        'riff',
                                        'motif',
                                        'leitmotiv',
                                        'theme',
                                        'melody',
                                        'accompaniment',
                                        'ostinato',
                                        'bass_line',
                                        'harmonic_progression',
                                        'rhythmic_pattern',
                                        'other'
                                      )),
  description             TEXT,

  -- Historical first appearance, only if not yet in the library
  -- e.g. "First appears in Wagner's Ring Cycle (1876)"
  -- If null, first appearance is deduced from part_section records
  first_appearance_notes  TEXT,

  metadata                JSONB,
  created_at              TIMESTAMPTZ DEFAULT now()
);


-- ============================================================
-- STEP 3 — Part Section (replaces musical_idea)
-- Represents what ONE instrument plays in ONE section (or part of it)
-- A section with N instruments has up to N PartSections
-- Multiple PartSections per instrument per section are allowed
-- (e.g. silence then melody = 2 PartSections for same instrument)
-- ============================================================

CREATE TABLE part_section (
  id                    UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),

  -- Core relationships
  section_id            UUID        NOT NULL REFERENCES section(id)          ON DELETE CASCADE,
  part_id               UUID        NOT NULL REFERENCES part(id)             ON DELETE CASCADE,
  analysis_layer_id     UUID        REFERENCES analysis_layer(id)            ON DELETE SET NULL,

  -- Optional link to a canonical pattern
  -- If null: this passage has no recurring pattern identity
  pattern_id            UUID        REFERENCES musical_pattern(id)           ON DELETE SET NULL,

  -- Position within the section (can be a subset of the section's measures)
  -- Allows multiple PartSections per instrument per section
  start_measure         INT,
  end_measure           INT,
  start_beat            FLOAT,
  end_beat              FLOAT,
  start_time_ms         INT,        -- secondary, for audio sync
  end_time_ms           INT,

  -- Role of this instrument in the texture at this moment
  role                  TEXT        CHECK (role IN (
                                      'melody',
                                      'harmony',
                                      'bass',
                                      'rhythm',
                                      'countermelody',
                                      'texture',
                                      'silence',
                                      'other'
                                    )),

  -- How this passage relates to the canonical pattern (if pattern_id is set)
  -- null = this IS the canonical form
  transformation_type   TEXT        CHECK (transformation_type IN (
                                      'transposition',
                                      'inversion',
                                      'retrograde',
                                      'augmentation',
                                      'diminution',
                                      'variation',
                                      'fragmentation',
                                      'development'
                                    )),
  -- Parameters of the transformation (flexible per type)
  -- transposition : {"interval": 2, "unit": "semitones", "direction": "up"}
  -- augmentation  : {"factor": 2}
  -- variation     : {"notes": "palm mute, simplified rhythm"}
  transformation_detail JSONB,

  -- Is this the canonical (reference) occurrence of the pattern?
  is_canonical          BOOLEAN     DEFAULT false,

  -- Narrative function of this passage in context
  narrative_function    TEXT        CHECK (narrative_function IN (
                                      'establishment',
                                      'intensification',
                                      'climax',
                                      'dissolution',
                                      'transition',
                                      'question',
                                      'answer'
                                    )),

  -- 0.0–1.0 confidence (relevant for automatic annotations)
  confidence            FLOAT       DEFAULT 1.0,

  notes                 TEXT,
  metadata              JSONB
);


-- ============================================================
-- STEP 4 — Chord Annotation (recreated, now linked to section)
-- Harmonic annotation at a precise score position
-- Independent of instruments — describes the harmony of the moment
-- ============================================================

CREATE TABLE chord_annotation (
  id                  UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),

  -- Linked to section (not part_section — harmony is instrument-independent)
  section_id          UUID    NOT NULL REFERENCES section(id) ON DELETE CASCADE,
  analysis_layer_id   UUID    REFERENCES analysis_layer(id)  ON DELETE SET NULL,

  -- Exact score position
  measure_number      INT     NOT NULL,
  beat                FLOAT   NOT NULL,
  duration_beats      FLOAT,

  -- Chord spelling
  root_pitch          TEXT,               -- 'E', 'F#', 'Bb'
  chord_quality       TEXT,               -- 'minor', 'major', 'dim', 'aug', 'sus4'
  extensions          TEXT[],             -- ARRAY['7', '9', 'b5']
  inversion           INT     DEFAULT 0,  -- 0=root, 1=first, 2=second
  bass_note           TEXT,               -- slash chord bass if different from root

  -- Functional analysis
  roman_numeral       TEXT,               -- 'i', 'bVII', 'V7/iv'
  key_context         TEXT,               -- local key at this chord
  harmonic_function   TEXT    CHECK (harmonic_function IN (
                                'tonic', 'dominant', 'subdominant',
                                'predominant', 'secondary_dominant',
                                'borrowed', 'chromatic', 'modal'
                              )),

  -- Modal context (rock, metal, film)
  modal_context       TEXT,               -- 'aeolian', 'mixolydian', 'phrygian'

  confidence          FLOAT   DEFAULT 1.0,
  notes               TEXT,
  metadata            JSONB
);


-- ============================================================
-- STEP 5 — Indexes
-- ============================================================

-- musical_pattern
CREATE INDEX idx_pattern_type      ON musical_pattern (pattern_type);

-- part_section
CREATE INDEX idx_ps_section        ON part_section (section_id);
CREATE INDEX idx_ps_part           ON part_section (part_id);
CREATE INDEX idx_ps_pattern        ON part_section (pattern_id);
CREATE INDEX idx_ps_measures       ON part_section (start_measure, end_measure);
CREATE INDEX idx_ps_layer          ON part_section (analysis_layer_id);
CREATE INDEX idx_ps_canonical      ON part_section (pattern_id, is_canonical);

-- chord_annotation
CREATE INDEX idx_chord_section     ON chord_annotation (section_id);
CREATE INDEX idx_chord_position    ON chord_annotation (measure_number, beat);
CREATE INDEX idx_chord_layer       ON chord_annotation (analysis_layer_id);