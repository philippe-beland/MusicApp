# Database Schema Reference

## Overview

The schema is split into two concerns:

- **Library** — the music catalogue: who made what, what files exist, how it's instrumented
- **Analysis** — annotations on top of the score: structure, patterns, harmony

All analysis references score positions via `(measure, beat)`, never by audio timestamp alone.

All tables live in the **`music`** Postgres schema (the Swift app and the Python service both pin to it);
the Discover feature has its own `discover` schema. Enum-like columns are foreign keys to catalog tables —
see [Enum Catalogs](#enum-catalogs).

---

## Table Map

```
universe ──┬── work (work.universe_id)
            └── musical_pattern (leitmotifs)

artist ──── work_artist ──── work ──── work_template
                               └── piece ──── credit
                                      ├── piece_leitmotif ── musical_pattern (leitmotiv)
                                      ├── file ── instrument (which part a score PDF is for)
                                      ├── section
                                      │     └── part_section ── musical_pattern
                                      └── sub_part ── part (Work level)
                                                 ├── instrument ── instrument_family
                                                 ├── instrument_variant
                                                 └── tuning

genre (self-referential tree)
```

---

## Library Tables

### `artist`

Person, ensemble, or alias. External IDs (mbid, spotify_id, qobuz_id) for cross-referencing.

| Column | Type | Notes |
|---|---|---|
| `name` | TEXT | Required |
| `type` | TEXT | `person`, `ensemble`, `alias` |
| `birth_date` / `death_date` | DATE | For persons |
| `country` | TEXT | |
| `members` | TEXT[] | For ensembles |
| `mbid`, `spotify_id`, `qobuz_id` | TEXT | External IDs |
| `image_url` | TEXT | Photo on Bunny CDN; NULL shows initials (migration 016) |
| `given_name` | TEXT | People only: first name(s); `name` stays natural order "Ludwig van Beethoven" (migration 017) |
| `family_name` | TEXT | People only: last name, used for sorting/index (migration 017) |


### `work`

A musical work: album, multi-movement work, single-movement work, soundtrack, opera. Groups its pieces.
`work_type` says how the work behaves in the app; `form` says what kind of music it is.

| Column | Type | Notes |
|---|---|---|
| `title` | TEXT | Required |
| `work_type` | TEXT | `album`, `multi_movement`, `single_movement`, `soundtrack`, `opera`, `other` |
| `form` | TEXT | Optional musical form (catalog `work_form`): `symphony`, `concerto`, `sonata`, `suite`, `tone_poem`, … (migration 018) |
| `opus` | TEXT | Composer-assigned opus number: 'Op. 67', 'Op. 49' |
| `catalogue_number` | TEXT | Scholar catalogue: 'BWV 1007', 'K. 550', 'D. 960' |
| `release_date` | DATE | |
| `premiere_date` / `premiere_location` | DATE / TEXT | Classical premieres |
| `film_title` / `director` | TEXT | For soundtracks |
| `label`, `producer`, `recording_studio` | TEXT | Commercial release credits |
| `universe_id` | UUID FK | Optional universe the work belongs to; its pieces inherit it (migration 019) |
| `awards` | TEXT[] | |
| `artwork_url` | TEXT | Bunny CDN URL |
| `mbid`, `spotify_id`, `qobuz_id` | TEXT | External IDs |

Artists are linked via `work_artist`, not via a direct `artist_id` column.

> `work.year` (INT) also exists in the database but is not used by the Python or Swift models; `release_date` is the source of truth.


### `universe`

A film, game or opera universe that owns leitmotifs (migration 019). Works join it through
`work.universe_id` (one universe per work); deleting a universe keeps its works and
leitmotifs and just clears their `universe_id`.

| Column | Type | Notes |
|---|---|---|
| `name` | TEXT | Required, unique case-insensitively |
| `description`, `notes` | TEXT | |
| `artwork_url` | TEXT | Bunny CDN URL |


### `work_artist`

Many-to-many join between `work` and `artist` with a role. Replaces the old single `work.artist_id` FK.

| Column | Type | Notes |
|---|---|---|
| `role` | TEXT | `composer`, `lyricist`, `arranger`, `performer`, `conductor`, `featured`, `other` |
| `order_index` | INT | Display order when multiple artists share a role |

Unique constraint on `(work_id, artist_id, role)`.

```python
work.primary_composer  # → first artist with role='composer', else first artist
```


### `piece`

An individual track or movement within a work.

| Column | Type | Notes |
|---|---|---|
| `work_id` | UUID FK | Parent work |
| `piece_number` | INT | Track number / movement number |
| `title` | TEXT | |
| `genre_id` | UUID FK | References `genre` tree |
| `key_signature` | TEXT | 'E minor', 'F# major' |
| `modal_flavor` | TEXT | 'aeolian', 'dorian', 'mixolydian' |
| `time_signature` | TEXT | '4/4', '6/8' |
| `tempo_bpm` | FLOAT | |
| `duration_ms` | INT | |
| `difficulty_level` | TEXT | `beginner`, `intermediate`, `advanced`, `expert` |
| `feel` | TEXT | 'swing', 'straight', 'shuffle' |
| `form` | TEXT | 'AABA', 'verse-chorus', 'sonata form' |
| `scene_description` / `time_code` | TEXT | For film music |
| `listened`, `score_read`, `transcribed`, `analyzed`, `played` | BOOLEAN | Progress flags |
| `mbid`, `spotify_id`, `qobuz_id`, `isrc` | TEXT | External IDs |


### `credit`

Structured per-piece personnel — who played or contributed what.

| Column | Type | Notes |
|---|---|---|
| `piece_id` | UUID FK | |
| `artist_id` | UUID FK | Optional — use `name` for unlisted people |
| `name` | TEXT | Free text fallback when no artist entry exists |
| `role` | TEXT | Free text: 'lead guitar', 'producer', 'conductor', 'piano' |
| `instrument_id` | UUID FK | Links to instrument for playing roles |
| `order_index` | INT | |


### `file`

Source files attached to a piece. Multiple files per piece are allowed.

| Column | Type | Notes |
|---|---|---|
| `piece_id` | UUID FK | |
| `source_type` | TEXT | `musicxml`, `musescore`, `guitar_pro`, `midi`, `audio`, `pdf_score`, `video`, `artwork` |
| `instrument_id` | UUID FK | Instrument a score PDF is for (Guitar, Bass Guitar, Drums…); NULL for audio and full scores |
| `storage_url` | TEXT | Bunny CDN URL |


### `genre`

Self-referential genre tree. Any depth is supported.

| Column | Type | Notes |
|---|---|---|
| `name` | TEXT | 'Rock', 'Metal', 'Thrash Metal' |
| `slug` | TEXT | URL-safe: 'thrash-metal' |
| `parent_id` | UUID FK | NULL = root genre |

**SQL helper:**
```sql
-- Returns the genre itself + all descendants
SELECT * FROM piece
WHERE genre_id IN (SELECT id FROM genre_descendants('<rock-uuid>'));
```

Seeded tree (depth shown by indentation):
```
Classical → Baroque, Romantic, Contemporary Classical
Jazz → Bebop, Modal Jazz, Free Jazz, Fusion
Rock → Blues Rock, Progressive Rock, Punk, Alternative Rock, Metal
  Metal → Heavy Metal, Thrash Metal, Death Metal, Doom Metal,
          Black Metal, Progressive Metal, Groove Metal, Power Metal
Pop → Synth-pop, Dance-pop, Art Pop
Electronic → Ambient, Techno, House, Industrial, Drum and Bass
Film Score
Other
```

---

## Instrumentation Tables

See [INSTRUMENTS.md](INSTRUMENTS.md) for the full design rationale.

### `instrument_family`

Self-referential family tree (Strings → Bowed Strings → Violin family).

### `instrument`

Reference data — the abstract instrument concept.

| Column | Notes |
|---|---|
| `name` | 'Guitar', 'Piano', 'Alto Saxophone' |
| `instrument_family_id` | FK to family |
| `transposition` | 'Bb', 'Eb', null = concert pitch |
| `aliases` | TEXT[] — used for fuzzy matching during import |

Key design: **Guitar is one instrument**, not three. Electric/Acoustic/Classical are variants.

### `instrument_variant`

Physical or technical implementation of an instrument.

| Column | Notes |
|---|---|
| `instrument_id` | FK to instrument |
| `name` | 'Electric', 'Acoustic', 'Classical', '7-string', 'Grand', 'Fretless'… |
| `aliases` | TEXT[] |

Unique constraint on `(instrument_id, name)`.

### `tuning`

Reference tunings, linked to a base instrument.

| Column | Notes |
|---|---|
| `name` | 'E standard', 'Drop D', 'DADGAD' |
| `notes` | TEXT[] — e.g. `ARRAY['E2','A2','D3','G3','B3','E4']` |
| `instrument_id` | FK to instrument (e.g. Guitar, Bass Guitar) |
| `description` | Human-readable description |

### `part`

Instrument group at **Work** level — the global instrumentation / *effectif*.

| Column | Notes |
|---|---|
| `work_id` | FK to work |
| `name` | 'Guitars', 'Violin I', 'Alto Sax 1' |
| `instrument_id` | FK to instrument |

Parts are shared across all pieces of the work. No piece-specific data lives here.

### `sub_part`

Concrete track at **Piece** level — the row in the analysis grid.

| Column | Notes |
|---|---|
| `part_id` | FK to part (Work level group) |
| `piece_id` | FK to piece |
| `name` | 'Guitar 1', 'Violin I.1' |
| `tuning_id` | FK to tuning (optional) |
| `instrument_variant_id` | FK to instrument_variant (optional) |
| `processing` | `clean`, `distorted`, `overdrive`, `acoustic`, `muted`, `palm_mute`, `harmonics`, `other` |
| `musicxml_part_id` | Part id from MusicXML file |
| `staff_count` | 2 for piano, 1 otherwise |
| `order_index` | Display order |

**SQL helper:**
```sql
-- Find or create Part, then create SubPart
SELECT create_sub_part(
  p_piece_id      := 'uuid',
  p_part_name     := 'Guitars',
  p_sub_part_name := 'Guitar 1',
  p_tuning_id     := 'uuid-or-null',
  p_processing    := 'distorted'
);
```

---

## Structure Tables

### `section`

Formal divisions of a piece — self-referential for nested structures.

| Column | Notes |
|---|---|
| `piece_id` | FK |
| `parent_section_id` | FK to self — null = root section |
| `label` | 'Intro', 'Verse 1', 'Exposition', 'Development' |
| `section_type` | Controlled enum |
| `start_measure` / `end_measure` | Score position |
| `start_time_ms` / `end_time_ms` | Audio position (optional) |
| `key_context` | Local key if modulation occurs |
| `time_signature` / `tempo_bpm` | Local overrides |

---

## Analysis Tables

### `analysis_layer`

Annotation ownership — separates who annotated what, and how.

| Column | Notes |
|---|---|
| `piece_id` | |
| `label` | 'Harmonic analysis — main', 'music21 auto v1' |
| `created_by` | 'user:alice', 'algo:music21' |
| `layer_type` | `human`, `automatic`, `hybrid` |
| `is_canonical` | The "official" reference layer |

### `musical_pattern`

An abstract recurring idea — a riff, motif, theme, bass line, etc.

| Column | Notes |
|---|---|
| `name` | 'Main riff', 'Fate motif' |
| `pattern_type` | `riff`, `motif`, `theme`, `melody`, `ostinato`, `bass_line`, `harmonic_progression`, etc. |
| `first_appearance_notes` | Free-text description of the canonical form |
| `universe_id` | FK to universe — set on leitmotifs (migration 019) |
| `associated_with` | What a leitmotif stands for: 'Darth Vader', 'The Shire' |
| `canonical_key` | Key of the reference statement: 'G minor' |

A **leitmotif** is a pattern with `pattern_type = 'leitmotiv'`, normally in a universe. Its tagged
appearances are `piece_leitmotif` rows.

### `piece_leitmotif`

One occurrence of a leitmotif in a piece (migration 019). Positioned by audio time first, since
film cues are usually audio-only; measures are optional. Several rows per piece and motif are allowed.
A leitmotif with occurrences can't be deleted until they are removed (`ON DELETE RESTRICT`).

| Column | Notes |
|---|---|
| `piece_id` | FK to piece (cascades) |
| `pattern_id` | FK to musical_pattern |
| `start_time_ms` / `end_time_ms` | Audio position; end must not precede start |
| `start_measure` / `end_measure` | Score position (optional) |
| `key_signature`, `modal_flavor` | Local key and mode of this statement |
| `transformation_type` | Catalog; NULL = canonical form |
| `variation_label` | Free text: 'slow, solo horn, minor' |
| `instrumentation` / `instrument_id` | Who plays it (free text, optional instrument) |
| `role` | `part_role` catalog: melody, countermelody… |
| `narrative_function` | Catalog: establishment, climax… |
| `dramatic_context` | What is on screen: 'Vader enters' |
| `is_first_statement` | First appearance in the universe |
| `confidence` | 0.0–1.0 |
| `notes`, `order_index` | |

No new enum catalogs: `transformation_type`, `part_role` and `narrative_function` are reused.

### `part_section`

One occurrence of a pattern in a specific SubPart × Section cell. Several rows per cell are allowed
(e.g. silence, then melody).

| Column | Notes |
|---|---|
| `sub_part_id` | FK to sub_part |
| `section_id` | FK to section |
| `analysis_layer_id` | FK to analysis_layer (optional) |
| `pattern_id` | FK to musical_pattern (optional) |
| `start_measure` / `end_measure` | Position within the section (can be a subset) |
| `start_beat` / `end_beat` | Beat position |
| `start_time_ms` / `end_time_ms` | Audio position (optional) |
| `role` | `melody`, `harmony`, `bass`, `rhythm`, `countermelody`, `texture`, `silence`, `other` |
| `transformation_type` | `transposition`, `inversion`, `retrograde`, `augmentation`, `diminution`, `variation`, `fragmentation`, `development` — NULL = this *is* the canonical form |
| `transformation_detail` | JSONB, e.g. `{"interval": 2, "unit": "semitones", "direction": "up"}` |
| `is_canonical` | True on the first / reference occurrence |
| `narrative_function` | `establishment`, `intensification`, `climax`, `dissolution`, `transition`, `question`, `answer` |
| `confidence` | 0.0–1.0 (for automatic annotations) |
| `notes`, `metadata` | Free text / JSONB |

### `chord_annotation`

Harmonic label at a precise score position.

| Column | Notes |
|---|---|
| `section_id` | FK to section |
| `analysis_layer_id` | FK (optional) |
| `measure_number` / `beat` | Score position |
| `root_pitch` | 'E', 'F#', 'Bb' |
| `chord_quality` | 'minor', 'major', 'dim', 'aug', 'sus4' |
| `extensions` | TEXT[] — e.g. `ARRAY['7','9','b5']` |
| `inversion` | 0=root, 1=first, 2=second |
| `bass_note` | Slash chord bass if different from root |
| `roman_numeral` | 'i', 'bVII', 'V7/iv' |
| `key_context` | Local key |
| `harmonic_function` | `tonic`, `dominant`, `subdominant`, `predominant`, `borrowed`, `modal`… |
| `modal_context` | 'aeolian', 'mixolydian', 'phrygian', 'dorian' |
| `duration_beats` | Length of the chord in beats (optional) |
| `confidence` | 0.0–1.0 (for automatic annotations) |
| `notes`, `metadata` | Free text / JSONB |

---

## Work Templates

Pre-defined instrumentation templates applied when creating a new Work (Swift app).

### `work_template`

| Column | Notes |
|---|---|
| `name` | 'String Quartet', 'Rock Band', 'Big Band'… |
| `genre_id` | FK to genre |

Seeded templates: String Quartet, Piano Trio, Brass Quintet, Romantic Orchestra, Film Orchestra, Rock Band, Metal Band, Big Band, Jazz Trio.

### `work_template_part`

| Column | Notes |
|---|---|
| `work_template_id` | FK |
| `instrument_id` | FK |
| `name` | 'Violin I', 'Guitars', 'Trumpet 1' |
| `default_sub_parts` | Suggested SubPart count when creating a Piece |

**Instrumentation philosophy** encoded in `default_sub_parts`:
- **Winds** → one part per player (`default_sub_parts = 1`), each reads a distinct voice
- **Strings** → one part per section (`default_sub_parts = 2` for divisi), players share material
- **Guitars** → one part (`default_sub_parts = N`), fluid studio track count

**SQL helper:**
```sql
SELECT apply_work_template(
  p_work_id     := 'uuid',
  p_template_id := 'uuid'
);
-- Copies all template parts into the Work as actual Part rows
```

---

## Migration History

| File | Changes |
|---|---|
| `initial_script.sql` | Base schema: artist, work, piece, part, file, section, analysis_layer, chord_annotation |
| `002_piece_progress_flags.sql` | piece.listened / score_read / transcribed / analyzed / played |
| `003_revise_analysis_tables.sql` | Drop musical_idea/archetype system; add musical_pattern + part_section |
| `004_add_instrument.sql` | instrument_family, instrument tables; tuning table + guitar/bass seeds |
| `005_add_tuning_to_part.sql` | Split part → Work level; create sub_part → Piece level; create_sub_part() |
| `006_instrument_variants.sql` | instrument_variant; tuning.instrument_id FK; sub_part.instrument_variant_id |
| `007_add_genre.sql` | genre tree; piece.genre_id FK; genre_descendants() |
| `008_add_work_template.sql` | part.instrument_id FK; work_template + apply_work_template() |
| `009_library_cleanup.sql` | work_artist; credit; drop work.genre, work.catalog_number, artist.genre |
| `010_add_rls_policies.sql` | Row-level security policies for the tables added in 006–009 |
| `011_enum_catalogs.sql` | Catalog tables for every enum; CHECK constraints replaced by foreign keys |
| `012_file_instrument.sql` | file.instrument_id (backfilled from score PDF filenames) |
| `016_artist_image_drop_file_is_primary.sql` | artist.image_url; drop file.is_primary |
| `017_artist_name_parts.sql` | artist.given_name / family_name; backfills safe "Last, First" names |
| `018_work_shape_and_form.sql` | work_type by behavior (multi/single movement); `work_form` catalog and work.form |
| `019_universe_and_piece_leitmotif.sql` | universe; work.universe_id; musical_pattern universe_id / associated_with / canonical_key; piece_leitmotif; RLS for universe, piece_leitmotif and musical_pattern |

---

## Enum Catalogs

Enum-like values (section types, roles, source types, …) live in small catalog tables
(`code` PK, `label`, `sort_order`) in the `music` schema, and the columns that use them are
foreign keys to `code` (migration 011). Catalogs: `artist_type`, `work_type`, `work_form`, `work_artist_role`,
`source_type`, `section_type`, `part_role`, `transformation_type`, `narrative_function`,
`processing`, `layer_type`, `pattern_type`, `harmonic_function`, `difficulty_level`.

**Adding a value:**

1. `INSERT INTO <catalog> (code, label, sort_order) VALUES (...)` in a new migration.
2. Add the case to the Python enum and the Swift enum.
3. Run `just check-enums` (from `services/api`) — it fails if the two enums and the DB disagree.

The registry mapping each catalog to its Python and Swift enum is `src/core/catalog.py`.
