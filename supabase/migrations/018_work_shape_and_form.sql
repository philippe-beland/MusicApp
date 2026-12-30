-- ============================================================
-- MIGRATION 018 — work types by behavior, plus work.form
--
-- work_type now says how a work behaves in the app, not what the
-- music is:
--   album            a release of independent tracks (label, studio…)
--   multi_movement   symphony, sonata, concerto, suite, quartet…
--   single_movement  tone poem, overture, étude… (work == its one piece)
--   soundtrack       film/screen music
--   opera            staged work
--   other
-- 'symphony' and 'suite' are folded into multi_movement; their old
-- meaning moves to the new work.form column.
--
-- work.form is the musical form (optional), a catalog like the others.
-- ============================================================

SET search_path TO music, public;

-- ---- Form catalog ------------------------------------------------------

CREATE TABLE work_form (
  code        TEXT  PRIMARY KEY,
  label       TEXT  NOT NULL,
  sort_order  INT   NOT NULL DEFAULT 0
);

INSERT INTO work_form (code, label, sort_order) VALUES
  ('symphony',   'Symphony',      0),
  ('concerto',   'Concerto',      1),
  ('sonata',     'Sonata',        2),
  ('suite',      'Suite',         3),
  ('chamber',    'Chamber work',  4),
  ('tone_poem',  'Tone poem',     5),
  ('overture',   'Overture',      6),
  ('prelude',    'Prelude',       7),
  ('etude',      'Étude',         8),
  ('variations', 'Variations',    9),
  ('fugue',      'Fugue',         10),
  ('mass',       'Mass / Requiem', 11),
  ('song_cycle', 'Song cycle',    12),
  ('ballet',     'Ballet',        13),
  ('other',      'Other',         14);

alter table work_form enable row level security;
drop policy if exists "Read work_form" on work_form;
create policy "Read work_form" on work_form for select using (true);
grant select on work_form to anon, authenticated;

ALTER TABLE work ADD COLUMN IF NOT EXISTS form TEXT;
ALTER TABLE work ADD CONSTRAINT work_form_fkey
  FOREIGN KEY (form) REFERENCES work_form(code) ON UPDATE CASCADE ON DELETE RESTRICT;

-- ---- Work types --------------------------------------------------------

INSERT INTO work_type (code, label, sort_order) VALUES
  ('multi_movement',  'Multi-movement work',  1),
  ('single_movement', 'Single-movement work', 2);

-- The old types become a type plus a form.
UPDATE work SET form = work_type WHERE work_type IN ('symphony', 'suite');
UPDATE work SET work_type = 'multi_movement' WHERE work_type IN ('symphony', 'suite');

DELETE FROM work_type WHERE code IN ('symphony', 'suite');
