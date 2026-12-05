# Instrument & Part System

## Core Philosophy

The instrument system is split into three levels of abstraction, each serving a distinct purpose:

```
Instrument      → what the instrument IS   (shared reference data)
Part            → who plays in a Work      (global instrumentation)
SubPart         → what they play in a Piece (concrete grid row)
```

---

## Instrument (reference data)

Instruments are stored as reference data in the database — not as code classes. This makes them available to both the Python backend and the Swift app without duplication.

### Family hierarchy

Instrument families are self-referential, supporting unlimited depth:

```
Woodwinds
  └── Saxophones
        ├── Alto Saxophone
        ├── Tenor Saxophone
        └── Baritone Saxophone
Strings
  ├── Bowed Strings
  │     ├── Violin, Viola, Cello, Double Bass
  │     └── Viol family
  └── Plucked Strings
        └── Harp, Lute, Mandolin…
Guitars                           ← family
  └── Guitar                      ← one instrument
Keyboards
  └── Piano                       ← one instrument
```

### Key fields

| Field | Purpose |
|---|---|
| `name` | Canonical display name ('Guitar', 'Alto Saxophone') |
| `instrument_family_id` | Parent family |
| `transposition` | Concert pitch offset ('Bb', 'Eb', null = concert pitch) |
| `aliases` | TEXT[] — alternative names for fuzzy matching during import |

### Alias matching — Python registry

On first use, `instrument_matching.py` loads the full `instrument` table from the DB and builds an in-memory dict keyed by name and all aliases (case-insensitive). Canonical names always win; aliases fill gaps.

```python
find_instrument_by_name("Electric Guitar")  # → Instrument(name='Guitar')
find_instrument_by_name("Gtr 1")            # → Instrument(name='Guitar')  (word-overlap fallback)
find_instrument_by_name("Alto Sax")         # → Instrument(name='Alto Saxophone')
find_instrument_by_name(None)               # → None
```

If the DB is unreachable (no env vars, offline analysis), the registry falls back to an empty dict — all lookups return None without crashing.

---

## InstrumentVariant

The **variant** captures the physical or technical implementation of an instrument — it does not create a separate instrument entry.

```
Guitar
  ├── Acoustic    → aliases: 'acoustic guitar', 'folk guitar', 'steel guitar'
  ├── Electric    → aliases: 'electric guitar', 'lead guitar', 'rhythm guitar'
  ├── Classical   → aliases: 'classical guitar', 'nylon guitar', 'spanish guitar'
  ├── 7-string
  ├── 8-string
  ├── 12-string
  └── Lap Steel

Bass Guitar
  ├── 4-string
  ├── 5-string
  ├── 6-string
  └── Fretless

Piano
  ├── Grand
  ├── Upright
  ├── Digital     → aliases: 'electric piano', 'Rhodes', 'Wurlitzer'
  └── Prepared

Double Bass
  ├── Standard
  ├── 5-string    → aliases: 'extended range bass'
  └── Piccolo
```

### Why variants instead of separate instruments?

A score labelled "Electric Guitar" and one labelled "Acoustic Guitar" both use the Guitar instrument. The distinction matters for matching to the right tuning, for display, and for the Swift app UI — but it doesn't justify a separate instrument row with its own alias set.

With variants:
- `tuning.instrument_id → Guitar` — E standard applies to all Guitar variants
- `sub_part.instrument_variant_id → Electric` — the specific track is an electric guitar
- The instrument registry still matches "Electric Guitar" → Guitar via alias

### Variant lookup

```python
instrument = find_instrument_by_name("Electric Guitar")  # → Guitar
variant    = find_variant_for_instrument(instrument, "Electric Guitar")  # → Electric

# Stored on SubPart:
sub_part.instrument_variant_id = variant.id
```

The variant registry is scoped per instrument: looking up "5-string" on Guitar and "5-string" on Double Bass returns different variants.

---

## Part (Work level)

A `Part` represents an instrument group in the context of a `Work` — the global instrumentation or *effectif*. It does not contain piece-specific information.

### Key rules

- One `Part` per instrument group per Work (e.g. 'Guitars', 'Violin I', 'Alto Sax 1')
- `instrument_id` FK links to the base instrument (Guitar, Violin, Alto Saxophone)
- No tuning, no processing, no divisi at this level
- Parts are shared across all pieces in the Work

### Examples

```
Work: "Metallica — Black Album"
  Part: Guitars
  Part: Bass
  Part: Drums

Work: "Beethoven — Symphony No. 5"
  Part: Violin I
  Part: Violin II
  Part: Viola
  Part: Cello
  Part: Double Bass
  Part: Flute
  Part: Oboe
  ...
```

### Why no Lead/Rhythm distinction for guitars?

The lead/rhythm distinction is too ambiguous and genre-dependent to formalize at the `Part` level. A single `Part: Guitars` is used, and differentiation happens at the `SubPart` level via `name`, `tuning`, and `processing`.

---

## SubPart (Piece level)

A `SubPart` is the concrete track within a specific `Piece` — the actual row in the analysis grid. It always belongs to both a `Part` (group) and a `Piece`.

### Key rules

- Multiple SubParts per Part per Piece are allowed (divisi, studio overdubs)
- `tuning_id` lives here, not on Part — tuning is piece/track-specific
- `processing` lives here — one processing type per SubPart (Hal Leonard convention)
- The analysis grid always shows SubParts, never Parts directly

### Examples

**Rock/Metal:**
```
Part: Guitars
  SubPart: "Guitar 1"   tuning: Eb standard   processing: distorted
  SubPart: "Guitar 2"   tuning: Eb standard   processing: clean
  SubPart: "Guitar 3"   tuning: Drop D        processing: distorted
```

**Classical strings (divisi):**
```
Part: Violin I
  SubPart: "Violin I.1"   (plays upper voice in divisi passages)
  SubPart: "Violin I.2"   (plays lower voice in divisi passages)
```

**Percussion (multiple instruments, one performer):**
```
Part: Percussion 1
  SubPart: "Marimba"
  SubPart: "Vibraphone"
  SubPart: "Snare"
```
Each percussion instrument gets its own SubPart regardless of how many performers are involved — the analysis reflects the sonic result, not the performance organization.

**Simple case (no divisi):**
```
Part: Alto Saxophone
  SubPart: "Alto Sax 1.1"   (single SubPart = degenerate case)
```

### Grid display

SubParts are displayed in the analysis grid, grouped by Part, grouped by instrument family:

```
▼ Woodwinds
  ▼ Saxophones
    ▼ Alto Sax          ← Part header (collapsible)
        Alto Sax 1.1    ← SubPart row
▼ Guitars
  ▼ Guitars             ← Part header
      Guitar 1          ← SubPart row
      Guitar 2          ← SubPart row
      Guitar 3          ← SubPart row
▼ Strings
  ▼ Violin I            ← Part header
      Violin I.1        ← SubPart row
      Violin I.2        ← SubPart row
```

---

## Pipeline: Adding an instrument to a Piece

```
User adds "Guitar 3" (distorted, Drop D) to Piece

  Step 1: Does Part "Guitars" exist in the Work?
    YES → use existing Part
    NO  → create Part "Guitars" in Work

  Step 2: Create SubPart
    name:       "Guitar 3"
    part_id:    → Guitars (Work level)
    piece_id:   → this Piece
    tuning_id:  → Drop D
    processing: → distorted
```

SQL helper function available: `create_sub_part(piece_id, part_name, sub_part_name, tuning_id, processing)`

---

## Analysis Grid

The grid is the core UI for analysis:

```
              Intro    Verse    Chorus   Bridge
Guitar 1        ●        ●        ●        ○
Guitar 2        ○        ●        ●        ●
Bass            ●        ●        ●        ●
Drums           ○        ●        ●        ●
```

- **Rows** = SubParts (grouped by Part, grouped by family)
- **Columns** = Sections (ordered by measure number)
- **Cell** = PartSection (what that SubPart plays in that Section)
- **Empty cell** = SubPart silent or not analyzed in that Section

Each cell can contain multiple PartSections (e.g. silence then melody within the same section).

---

## Tuning

Tunings are reference data linked to both an instrument and a SubPart:

```
tuning.instrument_id → instrument   (e.g. Guitar, Bass Guitar)
sub_part.tuning_id   → tuning
```

The `instrument_id` on `tuning` replaces the old `instrument_family_id` — it is now unambiguous. "E standard" belongs to Guitar, "Bass standard" belongs to Bass Guitar.

Common guitar and bass tunings are seeded in migration 004. Custom tunings can be added as needed.

Tuning lives at the SubPart level — different tracks in the same piece may use different tunings (e.g. one guitar in Eb standard, another in Drop C).

---

## Processing

Processing describes the signal chain / tone of a SubPart, following the Hal Leonard convention of one processing type per staff:

| Value | Description |
|---|---|
| `clean` | Clean electric tone |
| `distorted` | High-gain distortion |
| `overdrive` | Light to medium drive |
| `acoustic` | Acoustic guitar tone |
| `muted` | Muted/damped |
| `palm_mute` | Palm muted |
| `harmonics` | Natural or artificial harmonics |
| `other` | Any other processing |

Processing is optional and primarily relevant for guitar SubParts.
