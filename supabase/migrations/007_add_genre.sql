-- ============================================================
-- MIGRATION 007 — Genre hierarchy
--
-- Philosophy (from genres.py TODO):
--   Genres are broad categories that drive analysis *type*, not
--   just labels. Classical → no "Album"; Film Score → linked to
--   Movie; Rock/Metal → band instrumentation logic.
--
--   A work tagged at any depth (Thrash Metal) is reachable by
--   querying any ancestor (Metal, Rock). Use genre_descendants()
--   for that recursive lookup.
-- ============================================================


-- ============================================================
-- STEP 1 — genre table
-- ============================================================

CREATE TABLE genre (
  id        UUID  PRIMARY KEY DEFAULT uuid_generate_v4(),
  name      TEXT  NOT NULL UNIQUE,
  slug      TEXT  UNIQUE,      -- url/code-safe: 'thrash-metal'
  parent_id UUID  REFERENCES genre(id) ON DELETE SET NULL
);

CREATE INDEX idx_genre_parent ON genre (parent_id);


-- ============================================================
-- STEP 2 — Seed root genres (no parent)
-- ============================================================

INSERT INTO genre (name, slug) VALUES
  ('Classical',  'classical'),
  ('Jazz',       'jazz'),
  ('Rock',       'rock'),
  ('Pop',        'pop'),
  ('Electronic', 'electronic'),
  ('Film Score', 'film-score'),
  ('Other',      'other');


-- ============================================================
-- STEP 3 — Depth-2 subgenres
-- ============================================================

INSERT INTO genre (name, slug, parent_id) VALUES
  -- Classical
  ('Baroque',                'baroque',               (SELECT id FROM genre WHERE slug = 'classical')),
  ('Romantic',               'romantic',              (SELECT id FROM genre WHERE slug = 'classical')),
  ('Contemporary Classical', 'contemporary-classical',(SELECT id FROM genre WHERE slug = 'classical')),
  -- Jazz
  ('Bebop',                  'bebop',                 (SELECT id FROM genre WHERE slug = 'jazz')),
  ('Modal Jazz',             'modal-jazz',            (SELECT id FROM genre WHERE slug = 'jazz')),
  ('Free Jazz',              'free-jazz',             (SELECT id FROM genre WHERE slug = 'jazz')),
  ('Fusion',                 'fusion',                (SELECT id FROM genre WHERE slug = 'jazz')),
  -- Rock
  ('Blues Rock',             'blues-rock',            (SELECT id FROM genre WHERE slug = 'rock')),
  ('Progressive Rock',       'progressive-rock',      (SELECT id FROM genre WHERE slug = 'rock')),
  ('Punk',                   'punk',                  (SELECT id FROM genre WHERE slug = 'rock')),
  ('Alternative Rock',       'alternative-rock',      (SELECT id FROM genre WHERE slug = 'rock')),
  ('Metal',                  'metal',                 (SELECT id FROM genre WHERE slug = 'rock')),
  -- Pop
  ('Synth-pop',              'synth-pop',             (SELECT id FROM genre WHERE slug = 'pop')),
  ('Dance-pop',              'dance-pop',             (SELECT id FROM genre WHERE slug = 'pop')),
  ('Art Pop',                'art-pop',               (SELECT id FROM genre WHERE slug = 'pop')),
  -- Electronic
  ('Ambient',                'ambient',               (SELECT id FROM genre WHERE slug = 'electronic')),
  ('Techno',                 'techno',                (SELECT id FROM genre WHERE slug = 'electronic')),
  ('House',                  'house',                 (SELECT id FROM genre WHERE slug = 'electronic')),
  ('Industrial',             'industrial',            (SELECT id FROM genre WHERE slug = 'electronic')),
  ('Drum and Bass',          'drum-and-bass',         (SELECT id FROM genre WHERE slug = 'electronic'));


-- ============================================================
-- STEP 4 — Depth-3: Metal subgenres
-- ============================================================

INSERT INTO genre (name, slug, parent_id) VALUES
  ('Heavy Metal',      'heavy-metal',      (SELECT id FROM genre WHERE slug = 'metal')),
  ('Thrash Metal',     'thrash-metal',     (SELECT id FROM genre WHERE slug = 'metal')),
  ('Death Metal',      'death-metal',      (SELECT id FROM genre WHERE slug = 'metal')),
  ('Doom Metal',       'doom-metal',       (SELECT id FROM genre WHERE slug = 'metal')),
  ('Black Metal',      'black-metal',      (SELECT id FROM genre WHERE slug = 'metal')),
  ('Progressive Metal','progressive-metal',(SELECT id FROM genre WHERE slug = 'metal')),
  ('Groove Metal',     'groove-metal',     (SELECT id FROM genre WHERE slug = 'metal')),
  ('Power Metal',      'power-metal',      (SELECT id FROM genre WHERE slug = 'metal'));


-- ============================================================
-- STEP 5 — Recursive helper: all descendants of a genre
--
-- Usage:
--   SELECT * FROM piece
--   WHERE genre_id IN (SELECT id FROM genre_descendants('<rock-uuid>'));
-- ============================================================

CREATE OR REPLACE FUNCTION genre_descendants(root_id UUID)
RETURNS TABLE (id UUID) AS $$
  WITH RECURSIVE tree AS (
    SELECT genre.id FROM genre WHERE genre.id = root_id
    UNION ALL
    SELECT g.id FROM genre g JOIN tree t ON g.parent_id = t.id
  )
  SELECT tree.id FROM tree;
$$ LANGUAGE sql STABLE;


-- ============================================================
-- STEP 6 — Add genre_id to piece; migrate old text column
-- ============================================================

ALTER TABLE piece ADD COLUMN genre_id UUID REFERENCES genre(id) ON DELETE SET NULL;

-- Carry over any existing genre text values
UPDATE piece
SET genre_id = (
  SELECT id FROM genre WHERE slug =
    CASE piece.genre
      WHEN 'classical'  THEN 'classical'
      WHEN 'film_score' THEN 'film-score'
      WHEN 'jazz'       THEN 'jazz'
      WHEN 'rock'       THEN 'rock'
      WHEN 'metal'      THEN 'metal'
      WHEN 'pop'        THEN 'pop'
      WHEN 'electronic' THEN 'electronic'
      WHEN 'other'      THEN 'other'
    END
)
WHERE piece.genre IS NOT NULL;

ALTER TABLE piece DROP COLUMN IF EXISTS genre;

CREATE INDEX idx_piece_genre ON piece (genre_id);
