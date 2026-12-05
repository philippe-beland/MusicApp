-- ============================================================
-- STEP 1 — Create tables
-- ============================================================

CREATE TABLE IF NOT EXISTS instrument_family (
  id        UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),
  name      TEXT    NOT NULL UNIQUE,
  parent_id UUID    REFERENCES instrument_family(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS instrument (
  id                   UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),
  name                 TEXT    NOT NULL UNIQUE,
  instrument_family_id UUID    REFERENCES instrument_family(id) ON DELETE SET NULL,
  transposition        TEXT,
  aliases              TEXT[]  DEFAULT ARRAY[]::TEXT[]
);

CREATE INDEX IF NOT EXISTS idx_instrument_family ON instrument (instrument_family_id);


-- ============================================================
-- STEP 2 — Seed instrument families (two passes: roots then children)
-- ============================================================

INSERT INTO instrument_family (name, parent_id) VALUES
  ('Strings',     null),
  ('Woodwinds',   null),
  ('Brass',       null),
  ('Guitars',     null),
  ('Keyboards',   null),
  ('Voices',      null),
  ('Percussions', null);

INSERT INTO instrument_family (name, parent_id)
SELECT name, (SELECT id FROM instrument_family WHERE name = parent)
FROM (VALUES
  ('Horns',                'Brass'),
  ('Trombones',            'Brass'),
  ('Trumpets',             'Brass'),
  ('Tubas',                'Brass'),
  ('Harps',                'Strings'),
  ('Bowed Strings',        'Strings'),
  ('Plucked Strings',      'Strings'),
  ('Saxophones',           'Woodwinds'),
  ('Clarinets',            'Woodwinds'),
  ('Flutes',               'Woodwinds'),
  ('Oboes',                'Woodwinds'),
  ('Bassoons',             'Woodwinds'),
  ('Pitched Percussions',  'Percussions'),
  ('Unpitched Percussions','Percussions')
) AS t(name, parent);


-- ============================================================
-- STEP 3 — Seed instruments (all families resolved in one CTE)
-- ============================================================

WITH families AS (
  SELECT name, id FROM instrument_family
)
INSERT INTO instrument (name, instrument_family_id, transposition, aliases)
SELECT name, (SELECT id FROM families WHERE name = family), transposition, aliases
FROM (VALUES

  -- Brass
  ('French Horn',            'Horns',      'F',   ARRAY[]::TEXT[]),
  ('Wagner Tuba',            'Horns',      'F',   ARRAY[]::TEXT[]),
  ('Trombone',               'Trombones',  null,  ARRAY[]::TEXT[]),
  ('Bass Trombone',          'Trombones',  null,  ARRAY[]::TEXT[]),
  ('Contrabass Trombone',    'Trombones',  null,  ARRAY[]::TEXT[]),
  ('Trumpet',                'Trumpets',   'Bb',  ARRAY[]::TEXT[]),
  ('Piccolo Trumpet',        'Trumpets',   'A',   ARRAY[]::TEXT[]),
  ('Flugelhorn',             'Trumpets',   'Bb',  ARRAY[]::TEXT[]),
  ('Cornet',                 'Trumpets',   'Bb',  ARRAY[]::TEXT[]),
  ('Tuba',                   'Tubas',      null,  ARRAY[]::TEXT[]),
  ('Euphonium',              'Tubas',      null,  ARRAY[]::TEXT[]),
  ('Baritone Horn',          'Tubas',      null,  ARRAY[]::TEXT[]),

  -- Guitars
  ('Acoustic Guitar',  'Guitars', null, ARRAY['acoustic gtr', 'folk guitar', 'steel guitar']),
  ('Electric Guitar',  'Guitars', null, ARRAY['electric gtr', 'lead guitar', 'rhythm guitar', 'gtr', 'guitar']),
  ('Classical Guitar', 'Guitars', null, ARRAY['nylon guitar', 'spanish guitar', 'classical gtr']),
  ('Bass Guitar',      'Guitars', null, ARRAY['electric bass', 'bass gtr', 'bass']),

  -- Keyboards
  ('Piano',        'Keyboards', null, ARRAY[]::TEXT[]),
  ('Organ',        'Keyboards', null, ARRAY[]::TEXT[]),
  ('Harpsichord',  'Keyboards', null, ARRAY[]::TEXT[]),
  ('Synthesizer',  'Keyboards', null, ARRAY['synth']),
  ('Accordion',    'Keyboards', null, ARRAY[]::TEXT[]),

  -- Bowed Strings
  ('Treble Viol',  'Bowed Strings', null, ARRAY[]::TEXT[]),
  ('Tenor Viol',   'Bowed Strings', null, ARRAY[]::TEXT[]),
  ('Bass Viol',    'Bowed Strings', null, ARRAY[]::TEXT[]),
  ('Violin',       'Bowed Strings', null, ARRAY['vln', 'violin i', 'violin ii', '1st violin', '2nd violin']),
  ('Viola',        'Bowed Strings', null, ARRAY['vla', 'violas']),
  ('Cello',        'Bowed Strings', null, ARRAY['vc', 'vcl', 'violoncello', 'cellos']),
  ('Double Bass',  'Bowed Strings', null, ARRAY['db', 'contrabass', 'string bass', 'upright bass']),

  -- Harps
  ('Pedal Harp',  'Harps', null, ARRAY[]::TEXT[]),
  ('Celtic Harp', 'Harps', null, ARRAY[]::TEXT[]),

  -- Voices
  ('Singer',        'Voices', null, ARRAY['vocalist', 'vocals', 'voice']),
  ('Soprano',       'Voices', null, ARRAY[]::TEXT[]),
  ('Mezzo-Soprano', 'Voices', null, ARRAY[]::TEXT[]),
  ('Alto',          'Voices', null, ARRAY[]::TEXT[]),
  ('Countertenor',  'Voices', null, ARRAY[]::TEXT[]),
  ('Tenor',         'Voices', null, ARRAY[]::TEXT[]),
  ('Baritone',      'Voices', null, ARRAY[]::TEXT[]),
  ('Bass Voice',    'Voices', null, ARRAY['bass singer']),

  -- Woodwinds
  ('Bassoon',             'Bassoons',  null,  ARRAY[]::TEXT[]),
  ('Contrabassoon',       'Bassoons',  null,  ARRAY[]::TEXT[]),
  ('Clarinet',            'Clarinets', 'Bb',  ARRAY[]::TEXT[]),
  ('Eb Clarinet',         'Clarinets', 'Eb',  ARRAY[]::TEXT[]),
  ('Bass Clarinet',       'Clarinets', 'Bb',  ARRAY[]::TEXT[]),
  ('Contrabass Clarinet', 'Clarinets', 'Bb',  ARRAY[]::TEXT[]),
  ('Flute',               'Flutes',    null,  ARRAY[]::TEXT[]),
  ('Piccolo',             'Flutes',    null,  ARRAY[]::TEXT[]),
  ('Alto Flute',          'Flutes',    'G',   ARRAY[]::TEXT[]),
  ('Bass Flute',          'Flutes',    null,  ARRAY[]::TEXT[]),
  ('Oboe',                'Oboes',     null,  ARRAY[]::TEXT[]),
  ('English Horn',        'Oboes',     'F',   ARRAY[]::TEXT[]),
  ('Soprano Saxophone',   'Saxophones','Bb',  ARRAY['soprano sax', 'sop sax']),
  ('Alto Saxophone',      'Saxophones','Eb',  ARRAY['alto sax', 'alto']),
  ('Tenor Saxophone',     'Saxophones','Bb',  ARRAY['tenor sax', 'tenor']),
  ('Baritone Saxophone',  'Saxophones','Eb',  ARRAY['bari sax', 'baritone sax', 'bari']),
  ('Bass Saxophone',      'Saxophones','Bb',  ARRAY['bass sax']),

  -- Pitched Percussions
  ('Timpani',       'Pitched Percussions', null, ARRAY[]::TEXT[]),
  ('Marimba',       'Pitched Percussions', null, ARRAY[]::TEXT[]),
  ('Vibraphone',    'Pitched Percussions', null, ARRAY[]::TEXT[]),
  ('Xylophone',     'Pitched Percussions', null, ARRAY[]::TEXT[]),
  ('Glockenspiel',  'Pitched Percussions', null, ARRAY[]::TEXT[]),
  ('Celesta',       'Pitched Percussions', null, ARRAY[]::TEXT[]),
  ('Tubular Bells', 'Pitched Percussions', null, ARRAY[]::TEXT[]),

  -- Unpitched Percussions
  ('Drums',       'Unpitched Percussions', null, ARRAY['drum set', 'drum kit']),
  ('Snare Drum',  'Unpitched Percussions', null, ARRAY[]::TEXT[]),
  ('Bass Drum',   'Unpitched Percussions', null, ARRAY[]::TEXT[]),
  ('Cymbals',     'Unpitched Percussions', null, ARRAY[]::TEXT[]),
  ('Tam-Tam',     'Unpitched Percussions', null, ARRAY[]::TEXT[]),
  ('Tambourine',  'Unpitched Percussions', null, ARRAY[]::TEXT[]),
  ('Triangle',    'Unpitched Percussions', null, ARRAY[]::TEXT[]),
  ('Castanets',   'Unpitched Percussions', null, ARRAY[]::TEXT[])

) AS t(name, family, transposition, aliases);

-- ============================================================
-- STEP 4 — Tunings
-- ============================================================

CREATE TABLE tuning (
  id                   UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name                 TEXT NOT NULL UNIQUE,
  notes                TEXT[],
  instrument_family_id UUID REFERENCES instrument_family(id) ON DELETE SET NULL,
  description          TEXT
);

CREATE INDEX IF NOT EXISTS idx_tuning_family ON tuning (instrument_family_id);

-- Guitar tunings (6-string unless noted)
WITH fam AS (SELECT id FROM instrument_family WHERE name = 'Guitars')
INSERT INTO tuning (name, notes, instrument_family_id, description) VALUES
  ('E standard',      ARRAY['E','A','D','G','B','E'],          (SELECT id FROM fam), 'Standard 6-string tuning'),
  ('Eb standard',     ARRAY['Eb','Ab','Db','Gb','Bb','Eb'],    (SELECT id FROM fam), 'Half step down'),
  ('D standard',      ARRAY['D','G','C','F','A','D'],          (SELECT id FROM fam), 'Full step down'),
  ('C# standard',     ARRAY['C#','F#','B','E','G#','C#'],      (SELECT id FROM fam), 'One and a half steps down'),
  ('C standard',      ARRAY['C','F','Bb','Eb','G','C'],        (SELECT id FROM fam), 'Two steps down'),
  ('Drop D',          ARRAY['D','A','D','G','B','E'],          (SELECT id FROM fam), 'Low E dropped to D'),
  ('Drop C',          ARRAY['C','G','C','F','A','D'],          (SELECT id FROM fam), 'Full step down with drop'),
  ('Drop B',          ARRAY['B','F#','B','E','G#','C#'],       (SELECT id FROM fam), 'Drop tuning a step and a half down'),
  ('Drop A',          ARRAY['A','E','A','D','F#','B'],         (SELECT id FROM fam), 'Drop tuning two steps down'),
  ('Open G',          ARRAY['D','G','D','G','B','D'],          (SELECT id FROM fam), 'Open G chord when strummed open'),
  ('Open D',          ARRAY['D','A','D','F#','A','D'],         (SELECT id FROM fam), 'Open D chord when strummed open'),
  ('Open E',          ARRAY['E','B','E','G#','B','E'],         (SELECT id FROM fam), 'Open E chord when strummed open'),
  ('Open A',          ARRAY['E','A','E','A','C#','E'],         (SELECT id FROM fam), 'Open A chord when strummed open'),
  ('DADGAD',          ARRAY['D','A','D','G','A','D'],          (SELECT id FROM fam), 'Celtic / folk fingerstyle tuning'),
  ('Double Drop D',   ARRAY['D','A','D','G','B','D'],          (SELECT id FROM fam), 'Both E strings dropped to D'),
  -- Bass tunings
  ('Bass standard',   ARRAY['E','A','D','G'],                  (SELECT id FROM fam), '4-string bass standard tuning'),
  ('Bass Eb',         ARRAY['Eb','Ab','Db','Gb'],              (SELECT id FROM fam), '4-string bass half step down'),
  ('Bass Drop D',     ARRAY['D','A','D','G'],                  (SELECT id FROM fam), '4-string bass with low E dropped to D'),
  ('Bass 5-string',   ARRAY['B','E','A','D','G'],              (SELECT id FROM fam), '5-string bass standard tuning'),
  ('Custom',          NULL,                                    (SELECT id FROM fam), 'User-defined tuning');

-- A part now optionally references a tuning (e.g. Eb standard,
-- Drop D). Tuning cannot be auto-detected from MusicXML and is
-- set manually or from Guitar Pro imports.
-- ============================================================

ALTER TABLE part
  ADD COLUMN tuning_id UUID REFERENCES tuning(id) ON DELETE SET NULL;

CREATE INDEX idx_part_tuning ON part (tuning_id);