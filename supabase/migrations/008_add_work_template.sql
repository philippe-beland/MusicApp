-- ============================================================
-- MIGRATION 008 — Work Templates
--
-- A template defines a typical instrumentation (effectif)
-- that can be applied when creating a new Work.
-- Parts are COPIED from the template — the Work is independent after creation.
--
-- Instrumentation philosophy:
--   Winds   → one Part per player (Trumpet 1, Trumpet 2, …), default_sub_parts = 1
--             Each player reads a distinct voice in the score.
--   Strings → one Part per section (Violin I, Violin II, …), default_sub_parts = 2
--             Players share the same material; divisi is resolved within the section.
--   Guitars → one Part (Guitars), default_sub_parts = N
--             Studio reality: fluid number of guitar tracks under one umbrella.
-- ============================================================


-- ============================================================
-- STEP 0 — Upgrade part: instrument TEXT → instrument_id UUID FK
-- The original schema stored the instrument as a free-text name.
-- Now that the instrument table exists, use a proper FK.
-- ============================================================

ALTER TABLE part DROP COLUMN IF EXISTS instrument;
ALTER TABLE part ADD COLUMN instrument_id UUID REFERENCES instrument(id) ON DELETE SET NULL;

CREATE INDEX idx_part_instrument ON part (instrument_id);


-- ============================================================
-- STEP 1 — Tables
-- ============================================================

CREATE TABLE work_template (
  id          UUID  PRIMARY KEY DEFAULT uuid_generate_v4(),
  name        TEXT  NOT NULL UNIQUE,
  description TEXT,
  genre_id    UUID  REFERENCES genre(id) ON DELETE SET NULL,
  metadata    JSONB
);

CREATE TABLE work_template_part (
  id                UUID  PRIMARY KEY DEFAULT uuid_generate_v4(),
  work_template_id  UUID  NOT NULL REFERENCES work_template(id) ON DELETE CASCADE,
  instrument_id     UUID  REFERENCES instrument(id) ON DELETE SET NULL,
  name              TEXT  NOT NULL,
  order_index       INT   DEFAULT 0,
  default_sub_parts INT   DEFAULT 1
);

CREATE INDEX idx_template_part_template   ON work_template_part (work_template_id);
CREATE INDEX idx_template_part_instrument ON work_template_part (instrument_id);


-- ============================================================
-- STEP 2 — Helper: apply template to a Work
-- ============================================================

CREATE OR REPLACE FUNCTION apply_work_template(
  p_work_id     UUID,
  p_template_id UUID
)
RETURNS VOID AS $$
  INSERT INTO part (work_id, instrument_id, name)
  SELECT p_work_id, instrument_id, name
  FROM work_template_part
  WHERE work_template_id = p_template_id
  ORDER BY order_index;
$$ LANGUAGE sql;


-- ============================================================
-- STEP 3 — Seed all templates
-- ============================================================

INSERT INTO work_template (name, description, genre_id)
SELECT name, description, (SELECT id FROM genre WHERE slug = genre_slug)
FROM (VALUES
  ('String Quartet',     'Two violins, viola and cello',                                          'classical'),
  ('Piano Trio',         'Piano, violin and cello',                                               'classical'),
  ('Brass Quintet',      'Two trumpets, horn, trombone and tuba',                                 'classical'),
  ('Romantic Orchestra', 'Full romantic-era orchestra: pairs of winds, 4 horns, strings',         'classical'),
  ('Film Orchestra',     'Large studio orchestra with expanded brass, percussion and keyboards',   'film-score'),
  ('Rock Band',          'Standard rock lineup: guitars, bass and drums',                         'rock'),
  ('Metal Band',         'Standard metal lineup with expanded guitars',                           'metal'),
  ('Big Band',           '5 saxes, 4 trumpets, 4 trombones, rhythm section',                     'jazz'),
  ('Jazz Trio',          'Piano, bass and drums',                                                 'jazz')
) AS t(name, description, genre_slug);


-- ── String Quartet ───────────────────────────────────────────

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'String Quartet'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  ('Violin', 'Violin I',  0, 2),
  ('Violin', 'Violin II', 1, 2),
  ('Viola',  'Viola',     2, 2),
  ('Cello',  'Cello',     3, 2)
) AS i(name, part_name, order_index, default_sub_parts);


-- ── Piano Trio ───────────────────────────────────────────────

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'Piano Trio'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  ('Piano',  'Piano',  0, 1),
  ('Violin', 'Violin', 1, 1),
  ('Cello',  'Cello',  2, 1)
) AS i(name, part_name, order_index, default_sub_parts);


-- ── Brass Quintet ────────────────────────────────────────────

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'Brass Quintet'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  ('Trumpet',     'Trumpet 1', 0, 1),
  ('Trumpet',     'Trumpet 2', 1, 1),
  ('French Horn', 'Horn',      2, 1),
  ('Trombone',    'Trombone',  3, 1),
  ('Tuba',        'Tuba',      4, 1)
) AS i(name, part_name, order_index, default_sub_parts);


-- ── Romantic Orchestra ───────────────────────────────────────
-- Winds: one Part per player — each reads a distinct voice.
-- Strings: one Part per section — divisi handled within.

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'Romantic Orchestra'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  -- Woodwinds (one part per player)
  ('Flute',         'Flute 1',       0,  1),
  ('Flute',         'Flute 2',       1,  1),
  ('Piccolo',       'Piccolo',       2,  1),
  ('Oboe',          'Oboe 1',        3,  1),
  ('Oboe',          'Oboe 2',        4,  1),
  ('English Horn',  'English Horn',  5,  1),
  ('Clarinet',      'Clarinet 1',    6,  1),
  ('Clarinet',      'Clarinet 2',    7,  1),
  ('Bass Clarinet', 'Bass Clarinet', 8,  1),
  ('Bassoon',       'Bassoon 1',     9,  1),
  ('Bassoon',       'Bassoon 2',     10, 1),
  ('Contrabassoon', 'Contrabassoon', 11, 1),
  -- Brass (one part per player)
  ('French Horn',   'Horn 1',        12, 1),
  ('French Horn',   'Horn 2',        13, 1),
  ('French Horn',   'Horn 3',        14, 1),
  ('French Horn',   'Horn 4',        15, 1),
  ('Trumpet',       'Trumpet 1',     16, 1),
  ('Trumpet',       'Trumpet 2',     17, 1),
  ('Trumpet',       'Trumpet 3',     18, 1),
  ('Trombone',      'Trombone 1',    19, 1),
  ('Trombone',      'Trombone 2',    20, 1),
  ('Trombone',      'Trombone 3',    21, 1),
  ('Bass Trombone', 'Bass Trombone', 22, 1),
  ('Tuba',          'Tuba',          23, 1),
  -- Percussion
  ('Timpani',       'Timpani',       24, 1),
  ('Snare Drum',    'Snare Drum',    25, 1),
  ('Bass Drum',     'Bass Drum',     26, 1),
  ('Cymbals',       'Cymbals',       27, 1),
  -- Strings (one part per section, sub_parts = divisi)
  ('Violin',        'Violin I',      28, 2),
  ('Violin',        'Violin II',     29, 2),
  ('Viola',         'Viola',         30, 2),
  ('Cello',         'Cello',         31, 2),
  ('Double Bass',   'Double Bass',   32, 2)
) AS i(name, part_name, order_index, default_sub_parts);


-- ── Film Orchestra ───────────────────────────────────────────

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'Film Orchestra'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  -- Woodwinds (one part per player)
  ('Flute',         'Flute 1',       0,  1),
  ('Flute',         'Flute 2',       1,  1),
  ('Flute',         'Flute 3',       2,  1),
  ('Piccolo',       'Piccolo',       3,  1),
  ('Oboe',          'Oboe 1',        4,  1),
  ('Oboe',          'Oboe 2',        5,  1),
  ('English Horn',  'English Horn',  6,  1),
  ('Clarinet',      'Clarinet 1',    7,  1),
  ('Clarinet',      'Clarinet 2',    8,  1),
  ('Clarinet',      'Clarinet 3',    9,  1),
  ('Bass Clarinet', 'Bass Clarinet', 10, 1),
  ('Bassoon',       'Bassoon 1',     11, 1),
  ('Bassoon',       'Bassoon 2',     12, 1),
  ('Contrabassoon', 'Contrabassoon', 13, 1),
  -- Brass (one part per player)
  ('French Horn',   'Horn 1',        14, 1),
  ('French Horn',   'Horn 2',        15, 1),
  ('French Horn',   'Horn 3',        16, 1),
  ('French Horn',   'Horn 4',        17, 1),
  ('French Horn',   'Horn 5',        18, 1),
  ('French Horn',   'Horn 6',        19, 1),
  ('Trumpet',       'Trumpet 1',     20, 1),
  ('Trumpet',       'Trumpet 2',     21, 1),
  ('Trumpet',       'Trumpet 3',     22, 1),
  ('Trumpet',       'Trumpet 4',     23, 1),
  ('Trombone',      'Trombone 1',    24, 1),
  ('Trombone',      'Trombone 2',    25, 1),
  ('Trombone',      'Trombone 3',    26, 1),
  ('Bass Trombone', 'Bass Trombone', 27, 1),
  ('Tuba',          'Tuba',          28, 1),
  -- Pitched percussion
  ('Timpani',       'Timpani',       29, 1),
  ('Marimba',       'Marimba',       30, 1),
  ('Vibraphone',    'Vibraphone',    31, 1),
  ('Xylophone',     'Xylophone',     32, 1),
  ('Glockenspiel',  'Glockenspiel',  33, 1),
  ('Tubular Bells', 'Tubular Bells', 34, 1),
  -- Unpitched percussion
  ('Snare Drum',    'Snare Drum',    35, 1),
  ('Bass Drum',     'Bass Drum',     36, 1),
  ('Cymbals',       'Cymbals',       37, 1),
  ('Tam-Tam',       'Tam-Tam',       38, 1),
  -- Keyboards
  ('Piano',         'Piano',         39, 1),
  ('Organ',         'Organ',         40, 1),
  ('Synthesizer',   'Synthesizer',   41, 1),
  -- Strings (one part per section, sub_parts = divisi)
  ('Violin',        'Violin I',      42, 2),
  ('Violin',        'Violin II',     43, 2),
  ('Viola',         'Viola',         44, 2),
  ('Cello',         'Cello',         45, 2),
  ('Double Bass',   'Double Bass',   46, 2)
) AS i(name, part_name, order_index, default_sub_parts);


-- ── Rock Band ────────────────────────────────────────────────
-- Guitars: one Part, sub_parts = number of tracks

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'Rock Band'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  ('Guitar',      'Guitars', 0, 2),
  ('Bass Guitar', 'Bass',    1, 1),
  ('Drums',       'Drums',   2, 1),
  ('Singer',      'Vocals',  3, 1)
) AS i(name, part_name, order_index, default_sub_parts);


-- ── Metal Band ───────────────────────────────────────────────

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'Metal Band'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  ('Guitar',      'Guitars', 0, 3),
  ('Bass Guitar', 'Bass',    1, 1),
  ('Drums',       'Drums',   2, 1),
  ('Singer',      'Vocals',  3, 1)
) AS i(name, part_name, order_index, default_sub_parts);


-- ── Big Band ─────────────────────────────────────────────────
-- Winds: one part per player. Guitar: one part (studio approach).

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'Big Band'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  -- Saxophones (one part per player)
  ('Alto Saxophone',     'Alto Sax 1',    0,  1),
  ('Alto Saxophone',     'Alto Sax 2',    1,  1),
  ('Tenor Saxophone',    'Tenor Sax 1',   2,  1),
  ('Tenor Saxophone',    'Tenor Sax 2',   3,  1),
  ('Baritone Saxophone', 'Baritone Sax',  4,  1),
  -- Trumpets (one part per player)
  ('Trumpet',            'Trumpet 1',     5,  1),
  ('Trumpet',            'Trumpet 2',     6,  1),
  ('Trumpet',            'Trumpet 3',     7,  1),
  ('Trumpet',            'Trumpet 4',     8,  1),
  -- Trombones (one part per player)
  ('Trombone',           'Trombone 1',    9,  1),
  ('Trombone',           'Trombone 2',    10, 1),
  ('Trombone',           'Trombone 3',    11, 1),
  ('Bass Trombone',      'Bass Trombone', 12, 1),
  -- Rhythm section
  ('Piano',              'Piano',         13, 1),
  ('Guitar',             'Guitar',        14, 1),
  ('Bass Guitar',        'Bass',          15, 1),
  ('Drums',              'Drums',         16, 1)
) AS i(name, part_name, order_index, default_sub_parts);


-- ── Jazz Trio ────────────────────────────────────────────────

INSERT INTO work_template_part (work_template_id, instrument_id, name, order_index, default_sub_parts)
SELECT
  (SELECT id FROM work_template WHERE name = 'Jazz Trio'),
  (SELECT id FROM instrument WHERE name = i.name),
  i.part_name, i.order_index, i.default_sub_parts
FROM (VALUES
  ('Piano',       'Piano', 0, 1),
  ('Bass Guitar', 'Bass',  1, 1),
  ('Drums',       'Drums', 2, 1)
) AS i(name, part_name, order_index, default_sub_parts);
