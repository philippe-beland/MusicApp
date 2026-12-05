-- ============================================================
-- MIGRATION 011 — Enum catalog tables
--
-- Every enum-like TEXT column becomes a foreign key to a small
-- catalog table (code PK, label, sort_order) in the `music` schema,
-- replacing the hand-written CHECK constraints. The database is the
-- single source of truth: adding a value is one INSERT instead of
-- an ALTER TABLE, and `services/api/scripts/check_enums.py`
-- verifies the Python and Swift enums still match these tables.
--
-- Also adds enforcement where there was none:
--   artist.type, work.work_type, section.section_type
--
-- Generated from the Python enums (src/core/catalog.py).
-- ============================================================

SET search_path TO music, public;


-- ============================================================
-- STEP 1 — Catalog tables + seed data
-- ============================================================

CREATE TABLE artist_type (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO artist_type (code, label, sort_order) VALUES
  ('person', 'Person', 0),
  ('ensemble', 'Ensemble', 1),
  ('alias', 'Alias', 2);

CREATE TABLE work_type (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO work_type (code, label, sort_order) VALUES
  ('album', 'Album', 0),
  ('symphony', 'Symphony', 1),
  ('suite', 'Suite', 2),
  ('soundtrack', 'Soundtrack', 3),
  ('opera', 'Opera', 4),
  ('other', 'Other', 5);

CREATE TABLE work_artist_role (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO work_artist_role (code, label, sort_order) VALUES
  ('composer', 'Composer', 0),
  ('lyricist', 'Lyricist', 1),
  ('arranger', 'Arranger', 2),
  ('performer', 'Performer', 3),
  ('conductor', 'Conductor', 4),
  ('featured', 'Featured', 5),
  ('other', 'Other', 6);

CREATE TABLE source_type (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO source_type (code, label, sort_order) VALUES
  ('musicxml', 'MusicXML', 0),
  ('musescore', 'MuseScore', 1),
  ('guitar_pro', 'Guitar Pro', 2),
  ('midi', 'MIDI', 3),
  ('audio', 'Audio', 4),
  ('pdf_score', 'PDF Score', 5),
  ('video', 'Video', 6),
  ('artwork', 'Artwork', 7);

CREATE TABLE section_type (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO section_type (code, label, sort_order) VALUES
  ('intro', 'Intro', 0),
  ('verse', 'Verse', 1),
  ('pre_chorus', 'Pre-Chorus', 2),
  ('chorus', 'Chorus', 3),
  ('bridge', 'Bridge', 4),
  ('solo', 'Solo', 5),
  ('outro', 'Outro', 6),
  ('interlude', 'Interlude', 7),
  ('exposition', 'Exposition', 8),
  ('development', 'Development', 9),
  ('recapitulation', 'Recapitulation', 10),
  ('coda', 'Coda', 11),
  ('theme', 'Theme', 12),
  ('variation', 'Variation', 13),
  ('scene', 'Scene', 14),
  ('transition', 'Transition', 15),
  ('other', 'Other', 16);

CREATE TABLE part_role (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO part_role (code, label, sort_order) VALUES
  ('melody', 'Melody', 0),
  ('harmony', 'Harmony', 1),
  ('bass', 'Bass', 2),
  ('rhythm', 'Rhythm', 3),
  ('countermelody', 'Countermelody', 4),
  ('texture', 'Texture', 5),
  ('silence', 'Silence', 6),
  ('other', 'Other', 7);

CREATE TABLE transformation_type (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO transformation_type (code, label, sort_order) VALUES
  ('transposition', 'Transposition', 0),
  ('inversion', 'Inversion', 1),
  ('retrograde', 'Retrograde', 2),
  ('augmentation', 'Augmentation', 3),
  ('diminution', 'Diminution', 4),
  ('variation', 'Variation', 5),
  ('fragmentation', 'Fragmentation', 6),
  ('development', 'Development', 7);

CREATE TABLE narrative_function (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO narrative_function (code, label, sort_order) VALUES
  ('establishment', 'Establishment', 0),
  ('intensification', 'Intensification', 1),
  ('climax', 'Climax', 2),
  ('dissolution', 'Dissolution', 3),
  ('transition', 'Transition', 4),
  ('question', 'Question', 5),
  ('answer', 'Answer', 6);

CREATE TABLE processing (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO processing (code, label, sort_order) VALUES
  ('clean', 'Clean', 0),
  ('distorted', 'Distorted', 1),
  ('overdrive', 'Overdrive', 2),
  ('acoustic', 'Acoustic', 3),
  ('muted', 'Muted', 4),
  ('palm_mute', 'Palm Mute', 5),
  ('harmonics', 'Harmonics', 6),
  ('other', 'Other', 7);

CREATE TABLE layer_type (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO layer_type (code, label, sort_order) VALUES
  ('human', 'Human', 0),
  ('automatic', 'Automatic', 1),
  ('hybrid', 'Hybrid', 2);

CREATE TABLE pattern_type (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO pattern_type (code, label, sort_order) VALUES
  ('riff', 'Riff', 0),
  ('motif', 'Motif', 1),
  ('leitmotiv', 'Leitmotiv', 2),
  ('theme', 'Theme', 3),
  ('melody', 'Melody', 4),
  ('accompaniment', 'Accompaniment', 5),
  ('ostinato', 'Ostinato', 6),
  ('bass_line', 'Bass Line', 7),
  ('harmonic_progression', 'Harmonic Progression', 8),
  ('rhythmic_pattern', 'Rhythmic Pattern', 9),
  ('other', 'Other', 10);

CREATE TABLE harmonic_function (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO harmonic_function (code, label, sort_order) VALUES
  ('tonic', 'Tonic', 0),
  ('dominant', 'Dominant', 1),
  ('subdominant', 'Subdominant', 2),
  ('predominant', 'Predominant', 3),
  ('secondary_dominant', 'Secondary Dominant', 4),
  ('borrowed', 'Borrowed', 5),
  ('chromatic', 'Chromatic', 6),
  ('modal', 'Modal', 7);

CREATE TABLE difficulty_level (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO difficulty_level (code, label, sort_order) VALUES
  ('beginner', 'Beginner', 0),
  ('intermediate', 'Intermediate', 1),
  ('advanced', 'Advanced', 2),
  ('expert', 'Expert', 3);


-- ============================================================
-- STEP 2 — Swap CHECK constraints for foreign keys
-- ON UPDATE CASCADE lets a code be renamed in one place;
-- ON DELETE RESTRICT refuses to drop a value still in use.
-- ============================================================

ALTER TABLE artist ADD CONSTRAINT artist_type_fkey
  FOREIGN KEY (type) REFERENCES artist_type(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE work ADD CONSTRAINT work_work_type_fkey
  FOREIGN KEY (work_type) REFERENCES work_type(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE work_artist DROP CONSTRAINT work_artist_role_check;
ALTER TABLE work_artist ADD CONSTRAINT work_artist_role_fkey
  FOREIGN KEY (role) REFERENCES work_artist_role(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE file DROP CONSTRAINT file_source_type_check;
ALTER TABLE file ADD CONSTRAINT file_source_type_fkey
  FOREIGN KEY (source_type) REFERENCES source_type(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE section ADD CONSTRAINT section_section_type_fkey
  FOREIGN KEY (section_type) REFERENCES section_type(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE part_section DROP CONSTRAINT part_section_role_check;
ALTER TABLE part_section ADD CONSTRAINT part_section_role_fkey
  FOREIGN KEY (role) REFERENCES part_role(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE part_section DROP CONSTRAINT part_section_transformation_type_check;
ALTER TABLE part_section ADD CONSTRAINT part_section_transformation_type_fkey
  FOREIGN KEY (transformation_type) REFERENCES transformation_type(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE part_section DROP CONSTRAINT part_section_narrative_function_check;
ALTER TABLE part_section ADD CONSTRAINT part_section_narrative_function_fkey
  FOREIGN KEY (narrative_function) REFERENCES narrative_function(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE sub_part DROP CONSTRAINT sub_part_processing_check;
ALTER TABLE sub_part ADD CONSTRAINT sub_part_processing_fkey
  FOREIGN KEY (processing) REFERENCES processing(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE analysis_layer DROP CONSTRAINT analysis_layer_layer_type_check;
ALTER TABLE analysis_layer ADD CONSTRAINT analysis_layer_layer_type_fkey
  FOREIGN KEY (layer_type) REFERENCES layer_type(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE musical_pattern DROP CONSTRAINT musical_pattern_pattern_type_check;
ALTER TABLE musical_pattern ADD CONSTRAINT musical_pattern_pattern_type_fkey
  FOREIGN KEY (pattern_type) REFERENCES pattern_type(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE chord_annotation DROP CONSTRAINT chord_annotation_harmonic_function_check;
ALTER TABLE chord_annotation ADD CONSTRAINT chord_annotation_harmonic_function_fkey
  FOREIGN KEY (harmonic_function) REFERENCES harmonic_function(code) ON UPDATE CASCADE ON DELETE RESTRICT;

ALTER TABLE piece DROP CONSTRAINT piece_difficulty_level_check;
ALTER TABLE piece ADD CONSTRAINT piece_difficulty_level_fkey
  FOREIGN KEY (difficulty_level) REFERENCES difficulty_level(code) ON UPDATE CASCADE ON DELETE RESTRICT;


-- ============================================================
-- STEP 3 — Row-Level Security: readable by the app, written only by migrations
-- ============================================================

alter table artist_type enable row level security;
drop policy if exists "Read artist_type" on artist_type;
create policy "Read artist_type" on artist_type for select using (true);
grant select on artist_type to anon, authenticated;

alter table work_type enable row level security;
drop policy if exists "Read work_type" on work_type;
create policy "Read work_type" on work_type for select using (true);
grant select on work_type to anon, authenticated;

alter table work_artist_role enable row level security;
drop policy if exists "Read work_artist_role" on work_artist_role;
create policy "Read work_artist_role" on work_artist_role for select using (true);
grant select on work_artist_role to anon, authenticated;

alter table source_type enable row level security;
drop policy if exists "Read source_type" on source_type;
create policy "Read source_type" on source_type for select using (true);
grant select on source_type to anon, authenticated;

alter table section_type enable row level security;
drop policy if exists "Read section_type" on section_type;
create policy "Read section_type" on section_type for select using (true);
grant select on section_type to anon, authenticated;

alter table part_role enable row level security;
drop policy if exists "Read part_role" on part_role;
create policy "Read part_role" on part_role for select using (true);
grant select on part_role to anon, authenticated;

alter table transformation_type enable row level security;
drop policy if exists "Read transformation_type" on transformation_type;
create policy "Read transformation_type" on transformation_type for select using (true);
grant select on transformation_type to anon, authenticated;

alter table narrative_function enable row level security;
drop policy if exists "Read narrative_function" on narrative_function;
create policy "Read narrative_function" on narrative_function for select using (true);
grant select on narrative_function to anon, authenticated;

alter table processing enable row level security;
drop policy if exists "Read processing" on processing;
create policy "Read processing" on processing for select using (true);
grant select on processing to anon, authenticated;

alter table layer_type enable row level security;
drop policy if exists "Read layer_type" on layer_type;
create policy "Read layer_type" on layer_type for select using (true);
grant select on layer_type to anon, authenticated;

alter table pattern_type enable row level security;
drop policy if exists "Read pattern_type" on pattern_type;
create policy "Read pattern_type" on pattern_type for select using (true);
grant select on pattern_type to anon, authenticated;

alter table harmonic_function enable row level security;
drop policy if exists "Read harmonic_function" on harmonic_function;
create policy "Read harmonic_function" on harmonic_function for select using (true);
grant select on harmonic_function to anon, authenticated;

alter table difficulty_level enable row level security;
drop policy if exists "Read difficulty_level" on difficulty_level;
create policy "Read difficulty_level" on difficulty_level for select using (true);
grant select on difficulty_level to anon, authenticated;
