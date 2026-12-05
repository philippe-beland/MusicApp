-- ============================================================
-- MUSIC ANALYSIS PLATFORM — DATABASE SCHEMA
-- Version: 1.0
-- Compatible: Supabase (PostgreSQL + pgvector)
--
-- Philosophy:
--   - MusicXML files are the source of truth (stored as files)
--   - DB stores annotations and analysis layers only
--   - All annotations reference score positions via (part, measure, beat)
--   - analysis_layer enables multi-annotator and human vs algo
--   - musical_archetype + musical_idea = canonical form + occurrences
-- ============================================================


-- ============================================================
-- EXTENSIONS
-- ============================================================

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS vector;         -- pgvector: similarity search on embeddings


-- ============================================================
-- DROP TABLES (reverse dependency order)
-- ============================================================

DROP TABLE IF EXISTS chord_annotation      CASCADE;
DROP TABLE IF EXISTS idea_instrumentation  CASCADE;
DROP TABLE IF EXISTS idea_relation         CASCADE;
DROP TABLE IF EXISTS musical_idea          CASCADE;
DROP TABLE IF EXISTS musical_archetype     CASCADE;
DROP TABLE IF EXISTS section               CASCADE;
DROP TABLE IF EXISTS analysis_layer        CASCADE;
DROP TABLE IF EXISTS part                  CASCADE;
DROP TABLE IF EXISTS file                  CASCADE;
DROP TABLE IF EXISTS piece                 CASCADE;
DROP TABLE IF EXISTS work                  CASCADE;
DROP TABLE IF EXISTS artist                CASCADE;


-- ============================================================
-- LEVEL 1 — CATALOGUE
-- ============================================================

CREATE TABLE artist (
  id           UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  mbid         TEXT,        -- MusicBrainz Identifier for cross-referencing
  spotify_id   TEXT,        -- Spotify Artist ID for cross-referencing
  qobuz_id     TEXT,        -- Qobuz Artist ID for cross-referencing
  name         TEXT        NOT NULL,
  type         TEXT,
  genre        TEXT,
  birth_date    DATE,
  death_date    DATE,
  country       TEXT,
  members       TEXT[],     -- for ensembles: ARRAY['Member 1', 'Member 2']
  -- Stores: dates, nationality, instruments, biography links, etc.
  notes        TEXT,
  created_at   TIMESTAMPTZ DEFAULT now(),
  modified_at  TIMESTAMPTZ DEFAULT now()
);

-- Container work: album, symphony, soundtrack, opera...
-- A work groups multiple pieces (movements, tracks)
CREATE TABLE work (
  id           UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  mbid         TEXT,        -- MusicBrainz Identifier for cross-referencing
  spotify_id   TEXT,        -- Spotify Album ID for cross-referencing
  qobuz_id     TEXT,        -- Qobuz Album ID for cross-referencing
  catalog_number TEXT,        -- e.g. 'Op. 67', 'BWV 1007', 'K. 550'

  title        TEXT        NOT NULL,
  work_type    TEXT,
  artist_id    UUID        REFERENCES artist(id) ON DELETE SET NULL,
  genre       TEXT,
  country     TEXT,
  release_date DATE,
  year         INT,

  opus        TEXT,        -- e.g. 'Op. 67', 'BWV 1007', 'K. 550'
  premiere_date DATE,
  premiere_location TEXT,
  catalogue_number TEXT,        -- e.g. 'Op. 67', 'BWV 1007', 'K. 550'

  film_title  TEXT,        -- for soundtrack works
  director    TEXT,        -- for soundtrack works
  awards     TEXT[],     -- ARRAY['Oscar Best Original Score', 'Grammy Best Classical Album']

  artwork_url TEXT,        -- Bunny CDN URL for cover/artwork image
  label       TEXT,        -- record label for commercial releases
  producer    TEXT,        -- producer for commercial releases
  recording_studio TEXT,        -- recording studio for commercial releases
  notes      TEXT,
  -- Stores: label, catalog number, MBID, instrumentation overview, etc.
  created_at   TIMESTAMPTZ DEFAULT now(),
  modified_at    TIMESTAMPTZ DEFAULT now()
);

-- Individual piece: movement, song, track
CREATE TABLE piece (
  id             UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  work_id        UUID        REFERENCES work(id) ON DELETE SET NULL,
  mbid          TEXT,        -- MusicBrainz Identifier for cross-referencing
  spotify_id    TEXT,        -- Spotify Track ID for cross-referencing
  qobuz_id      TEXT,        -- Qobuz Track ID for cross-referencing
  isrc         TEXT,        -- ISRC code for cross-referencing

  title          TEXT,
  piece_number   INT,       -- e.g. 1, 2, 3 for symphony movements; track number for albums
  language       TEXT,
  composer       TEXT,
  librettist     TEXT,        -- for operas, musicals
  copyright       TEXT,        -- for commercial releases
  contributors   JSONB,
  key_signature  TEXT,        -- e.g. 'E minor', 'F# major', 'A mixolydian'
  modal_flavor    TEXT,        -- e.g. 'aeolian', 'dorian', 'mixolydian' (important for rock/film)
  time_signature TEXT,        -- e.g. '4/4', '6/8', '5/4'
  tempo_bpm      FLOAT,
  duration_ms    INT,

  difficulty_level  TEXT        CHECK (difficulty_level IN (
                              'beginner', 'intermediate', 'advanced', 'expert'
                            )),
  feel            TEXT,        -- e.g. 'swing', 'straight', 'shuffle'
  genre           TEXT,        -- e.g. 'classical', 'jazz', 'rock', 'metal', 'film_score'
  form            TEXT,        -- e.g. 'AABA', 'verse-chorus'

  scene_description TEXT,        -- for film music: what's happening on screen during this piece
  time_code       TEXT,        -- for film music: SMPTE timecode if synchronized to picture

  created_at     TIMESTAMPTZ DEFAULT now(),
  modified_at    TIMESTAMPTZ DEFAULT now()
);

-- Source files attached to a piece
-- .mscz = editing source | .xml = analysis source | audio = listening reference
-- is_primary = true marks the MusicXML used for all score references
CREATE TABLE file (
  id           UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  piece_id     UUID        NOT NULL REFERENCES piece(id) ON DELETE CASCADE,
  source_type  TEXT        NOT NULL CHECK (source_type IN (
                             'musicxml',    -- primary analysis source
                             'musescore',   -- editing source (.mscz)
                             'guitar_pro',  -- original import source
                             'midi',
                             'audio',       -- mp3, wav, flac
                             'pdf_score',
                             'video',
                             'artwork'      -- cover / artwork image
                           )),
  storage_url  TEXT,        -- Bunny CDN URL
  is_primary   BOOLEAN      DEFAULT false,

  created_at   TIMESTAMPTZ DEFAULT now(),
  modified_at TIMESTAMPTZ DEFAULT now()
);

-- Instruments / voices within a piece
-- musicxml_part_id bridges this table to the actual score file
-- e.g. "P1", "P2" as defined in the MusicXML <part-list>
CREATE TABLE part (
  id                UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),
  piece_id          UUID    NOT NULL REFERENCES piece(id) ON DELETE CASCADE,
  name              TEXT,                -- 'Violins I', 'Electric Guitar', 'Vocal'
  instrument        TEXT,                -- 'violin', 'electric_guitar', 'voice'
  staff_count       INT     DEFAULT 1,   -- 2 for piano (treble + bass clef)
  musicxml_part_id  TEXT,               -- exact id from MusicXML <part id="...">
  order_index       INT,                 -- display order in score

  created_at       TIMESTAMPTZ DEFAULT now(),
  modified_at      TIMESTAMPTZ DEFAULT now()
);


-- ============================================================
-- LEVEL 2 — ANALYSIS LAYER
-- Entry point for all annotations.
-- Separates who analyzed what, and how (human vs automatic).
-- Multiple layers can coexist on the same piece without conflict.
-- ============================================================

CREATE TABLE analysis_layer (
  id           UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  piece_id     UUID        NOT NULL REFERENCES piece(id) ON DELETE CASCADE,
  label        TEXT,        -- 'Harmonic analysis — main', 'music21 auto v1'
  created_by   TEXT,        -- 'user:alice', 'algo:music21', 'algo:ml_chord_v2'
  layer_type   TEXT        CHECK (layer_type IN (
                              'human',      -- manual annotation
                              'automatic',  -- generated by algorithm
                              'hybrid'      -- human-corrected automatic
                            )),
  is_canonical BOOLEAN     DEFAULT false,  -- the "official" reference layer
  notes        TEXT,

  created_at   TIMESTAMPTZ DEFAULT now(),
  modified_at  TIMESTAMPTZ DEFAULT now()
);


-- ============================================================
-- LEVEL 3 — FORMAL STRUCTURE
-- Self-referential: a section can contain sub-sections (infinite depth)
-- All positions reference the MusicXML via measure numbers
-- ============================================================

CREATE TABLE section (
  id                  UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),
  piece_id            UUID    NOT NULL REFERENCES piece(id) ON DELETE CASCADE,
  parent_section_id   UUID    REFERENCES section(id) ON DELETE SET NULL,  -- null = root section

  label               TEXT,   -- 'Intro', 'Verse 1', 'Exposition', 'Development'
  section_type        TEXT,

  -- Score position (primary reference — points into MusicXML file)
  start_measure       INT,
  end_measure         INT,
  -- Audio position (secondary — useful if audio file is synchronized)
  start_time_ms       INT,
  end_time_ms         INT,

  -- Local musical context (overrides piece-level defaults if present)
  key_context         TEXT,   -- local key if modulation occurs here
  time_signature      TEXT,   -- local time sig if it changes here
  tempo_bpm           FLOAT,  -- local tempo if it changes here

  order_index         INT,    -- ordering among sibling sections
  notes               TEXT,   -- analyst's free-text observations

  created_at         TIMESTAMPTZ DEFAULT now(),
  modified_at        TIMESTAMPTZ DEFAULT now()
);


-- ============================================================
-- LEVEL 4 — MUSICAL IDEAS
-- ============================================================

-- Archetype: the canonical, abstract form of a recurring idea
-- Exists independently of any piece — enables cross-work links (leitmotivs, citations)
CREATE TABLE musical_archetype (
  id             UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),
  name           TEXT    NOT NULL,   -- 'Enter Sandman main riff', 'Fate motif'
  archetype_type TEXT,
  description    TEXT,
  -- Stores: references, sources, cross-piece occurrences list, etc.
  created_at     TIMESTAMPTZ DEFAULT now(),
  modified_at    TIMESTAMPTZ DEFAULT now()
);

-- Musical idea: one concrete occurrence of an archetype in a piece
-- is_canonical = true marks the "reference" occurrence (the one that defines the archetype)
-- Self-referential: an idea can contain sub-ideas (e.g. a theme made of motifs)
CREATE TABLE musical_idea (
  id                   UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),
  section_id           UUID    NOT NULL REFERENCES section(id) ON DELETE CASCADE,
  parent_idea_id       UUID    REFERENCES musical_idea(id) ON DELETE SET NULL,
  archetype_id         UUID    REFERENCES musical_archetype(id) ON DELETE SET NULL,

  label                TEXT,
  idea_type            TEXT,

  -- Score position (primary reference — points into MusicXML file)
  start_measure        INT,
  end_measure          INT,
  start_beat           FLOAT,
  end_beat             FLOAT,
  -- Audio position (secondary)
  start_time_ms        INT,
  end_time_ms          INT,

  -- Relationship to archetype
  is_canonical         BOOLEAN DEFAULT false,
  -- How this occurrence differs from the canonical form:
  transformation_type  TEXT,
  -- Transformation parameters (flexible per type):
  --   transposition : {"interval": 2, "unit": "semitones", "direction": "up"}
  --   augmentation  : {"factor": 2, "unit": "rhythmic"}
  --   variation     : {"notes": "palm mute, texture change"}
  transformation_detail JSONB,

  -- Phrase iteration (for repeated progressions in pop/rock, e.g. chorus x4)
  phrase_number        INT,    -- 1, 2, 3, 4...
  narrative_function   TEXT,

  -- Rhythmic analysis
  rhythmic_pattern     TEXT,   -- e.g. 'long-short-short', 'dotted-quarter-eighth'
  metric_weight        TEXT,

  -- Semantic embedding for similarity search (MidiBERT / MusicBERT 768-dim)
  -- Populated by the Python analysis pipeline, not manually
  embedding            VECTOR(768),

  -- 0.0–1.0 confidence score (relevant for automatic annotations)
  confidence           FLOAT   DEFAULT 1.0,
  notes                TEXT,

  created_at     TIMESTAMPTZ DEFAULT now(),
  modified_at    TIMESTAMPTZ DEFAULT now()
);

-- Directed relations between distinct musical ideas
-- (different from transformation, which is occurrence → archetype)
-- e.g. "the chorus derives harmonically from the main riff"
CREATE TABLE idea_relation (
  id               UUID  PRIMARY KEY DEFAULT uuid_generate_v4(),
  source_idea_id   UUID  NOT NULL REFERENCES musical_idea(id) ON DELETE CASCADE,
  target_idea_id   UUID  NOT NULL REFERENCES musical_idea(id) ON DELETE CASCADE,
  relation_type    TEXT,
  notes            TEXT,

  created_at     TIMESTAMPTZ DEFAULT now(),
  modified_at    TIMESTAMPTZ DEFAULT now()
);

-- Orchestration of a musical idea: which parts play it and in what role
-- Enables queries like "find all moments where oboe doubles violins"
CREATE TABLE idea_instrumentation (
  id             UUID  PRIMARY KEY DEFAULT uuid_generate_v4(),
  idea_id        UUID  NOT NULL REFERENCES musical_idea(id) ON DELETE CASCADE,
  part_id        UUID  NOT NULL REFERENCES part(id) ON DELETE CASCADE,
  role           TEXT,
  -- If this part doubles another, which part and how
  doubling_of    UUID  REFERENCES part(id) ON DELETE SET NULL,
  doubling_type  TEXT,
  notes          TEXT,

  created_at     TIMESTAMPTZ DEFAULT now(),
  modified_at    TIMESTAMPTZ DEFAULT now()
);


-- ============================================================
-- LEVEL 5 — HARMONIC ANNOTATIONS
-- Attached to a musical idea + precise score position
-- Supports both functional (roman numeral) and modal analysis
-- ============================================================

CREATE TABLE chord_annotation (
  id                 UUID    PRIMARY KEY DEFAULT uuid_generate_v4(),
  idea_id            UUID    NOT NULL REFERENCES musical_idea(id) ON DELETE CASCADE,
  analysis_layer_id  UUID    REFERENCES analysis_layer(id) ON DELETE SET NULL,

  -- Exact score position (points into MusicXML file)
  measure_number     INT     NOT NULL,
  beat               FLOAT   NOT NULL,
  duration_beats     FLOAT,

  -- Chord spelling
  root_pitch         TEXT,               -- 'E', 'F#', 'Bb'
  chord_quality      TEXT,               -- 'minor', 'major', 'dim', 'aug', 'sus4'
  extensions         TEXT[],             -- e.g. ARRAY['7', '9', 'b5']
  inversion          INT     DEFAULT 0,  -- 0=root, 1=first, 2=second, 3=third
  bass_note          TEXT,               -- slash chord bass if different from root

  -- Functional / tonal analysis
  roman_numeral      TEXT,               -- 'i', 'bVII', 'V7/iv', 'II#'
  key_context        TEXT,               -- local key at this chord, e.g. 'E minor'
  harmonic_function  TEXT    CHECK (harmonic_function IN (
                               'tonic', 'dominant', 'subdominant',
                               'predominant', 'secondary_dominant',
                               'borrowed', 'chromatic', 'modal'
                             )),
  -- Modal context (essential for rock, metal, film music)
  modal_context      TEXT,               -- 'aeolian', 'mixolydian', 'phrygian', 'dorian'

  -- 0.0–1.0 confidence (relevant for automatic annotations)
  confidence         FLOAT   DEFAULT 1.0,
  notes              TEXT,
  created_at       TIMESTAMPTZ DEFAULT now(),
  modified_at      TIMESTAMPTZ DEFAULT now()
);


-- ============================================================
-- INDEXES
-- ============================================================

-- Score position lookups (most common query pattern)
CREATE INDEX idx_section_piece         ON section           (piece_id);
CREATE INDEX idx_section_measures      ON section           (piece_id, start_measure, end_measure);
CREATE INDEX idx_idea_section          ON musical_idea      (section_id);
CREATE INDEX idx_idea_archetype        ON musical_idea      (archetype_id);
CREATE INDEX idx_idea_measures         ON musical_idea      (start_measure, end_measure);
CREATE INDEX idx_chord_idea            ON chord_annotation  (idea_id);
CREATE INDEX idx_chord_position        ON chord_annotation  (measure_number, beat);
CREATE INDEX idx_instrumentation_idea  ON idea_instrumentation (idea_id);
CREATE INDEX idx_instrumentation_part  ON idea_instrumentation (part_id);
CREATE INDEX idx_part_piece            ON part              (piece_id);
CREATE INDEX idx_layer_piece           ON analysis_layer    (piece_id);

-- Canonical layer / idea lookup
CREATE INDEX idx_layer_canonical       ON analysis_layer    (piece_id, is_canonical);
CREATE INDEX idx_idea_canonical        ON musical_idea      (archetype_id, is_canonical);

-- Embedding similarity search (pgvector — cosine distance)
-- CREATE INDEX idx_idea_embedding        ON musical_idea
--   USING ivfflat (embedding vector_cosine_ops)
--   WITH (lists = 100);
