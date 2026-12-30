# Music Analysis Platform

## Vision

This platform was born from a simple frustration: **annotating scores on paper multiplies sources**. Pencil marks on a printed score, sticky notes, separate documents — none of them talk to each other, and none of them scale.

The goal is a **single source of annotations and analysis**, structured around the score itself, with the flexibility to display musical information at any level of detail — from a bird's-eye view of formal sections down to individual chord functions and voice leading.

### The core idea: de-editioning the score

A printed score is a flattened, opinionated view of several independent information layers: pitch and rhythm, editorial decisions, performance indications, implicit analytical choices (beaming, phrasing), and handwritten annotations added over time.

This platform separates those layers. Each analytical perspective — harmonic analysis, formal structure, motivic relationships, orchestration — lives in its own `AnalysisLayer` and can be toggled, compared, or combined independently. Think of it as **Photoshop layers for musical analysis**.

The MusicXML file remains the source of truth and stays in its native environment (MuseScore, for editing and printing). The database stores only annotations — everything references score positions via `(part, measure, beat)`, never duplicating the music itself.

### Multi-layer analytical model

```
Artist ─── work_artist ─── Work
                             └── Piece ─── credit ─── Artist
                                   ├── AnalysisLayer
                                   ├── Section
                                   │     └── PartSection ─── MusicalPattern
                                   ├── SubPart ─── Part (Work level)
                                   └── File (MusicXML, audio, score…)
```

### Repertoire scope

- **Classical** — sonata form, motivic development, roman numeral analysis, voice leading
- **Rock / Metal** — riff-based structure, modal harmony, tuning-aware part extraction
- **Film music** — leitmotiv tracking across cues, scene annotations, cross-work archetype links
- **Jazz** — lead sheet harmony, extended chords, modal contexts

### Two frontends, one database

**React web app** — the deep analysis workstation. Renders scores via OpenSheetMusicDisplay (OSMD), displays analytical layers as toggleable visual overlays, supports drill-down from formal sections to individual chord annotations. Backed by a FastAPI/Python backend for music21 analysis and ML pipelines.

**SwiftUI app** — the lightweight companion. Browse the library, read annotations, consult analysis on the go. Communicates directly with Supabase via the official Swift SDK — no Python backend required.

---

## Architecture

```
┌─────────────────────────────────┐     ┌──────────────────────────────┐
│         React + Python          │     │          Swift app            │
│                                 │     │                               │
│  Frontend React                 │     │  SwiftUI                      │
│    → OSMD (score rendering)     │     │    → Library browser          │
│    → Analytical overlays        │     │    → Annotations viewer       │
│    → Analysis visualisations    │     │    → Offline consultation     │
│                                 │     │                               │
│  Backend FastAPI (Python)       │     │  supabase-swift SDK           │
│    → music21 analysis           │     │    → Direct read/write        │
│    → ML / embeddings            │     │    → No own backend           │
│    → MusicXML ingestion         │     │                               │
└──────────────┬──────────────────┘     └──────────────┬───────────────┘
               └──────────────────┬─────────────────────┘
                            Supabase (Postgres)
                            Single source of truth
```

---

## Setup

```bash
python3.13 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env    # add SUPABASE_URL and SUPABASE_KEY
```

### Task runner (Justfile)

```bash
just analyze path/to/score.musicxml   # parse and print metadata
just load    path/to/score.musicxml   # parse and save to Supabase
just install                           # install dependencies
just clean                             # remove __pycache__ and .pyc files
```

---

## Project Structure

This folder is the Python service of the MusicApp monorepo (`services/api/`). Run all commands from here. The SQL migrations are shared with the Swift app and live in `supabase/migrations/` at the repo root.

```
services/api/
│
├── Justfile                    # task runner
├── analyze.py                  # CLI entry point
├── requirements.txt
│
├── src/
│   ├── core/
│   │   └── models/
│   │       ├── metadata/
│   │       │   ├── artist.py           # Artist (person, ensemble, alias)
│   │       │   ├── work.py             # Work (album, multi-movement, soundtrack…)
│   │       │   ├── work_artist.py      # Work ↔ Artist join with role
│   │       │   ├── piece.py            # Piece (track, movement)
│   │       │   ├── credit.py           # Per-piece personnel credit
│   │       │   ├── file.py             # Source file reference + SourceType
│   │       │   └── genres.py           # Genre (DB-backed, hierarchical tree)
│   │       │
│   │       ├── structure/
│   │       │   ├── part.py             # Part — instrument group at Work level
│   │       │   ├── sub_part.py         # SubPart — concrete track at Piece level
│   │       │   ├── section.py          # Section — formal structure (self-referential)
│   │       │   └── part_section.py     # PartSection — SubPart × Section cell
│   │       │
│   │       ├── music_elements/
│   │       │   ├── instrument.py       # Instrument (DB-backed reference data)
│   │       │   └── instrument_variant.py # InstrumentVariant (acoustic, electric…)
│   │       │
│   │       └── analysis/
│   │           ├── analysis_layer.py   # AnalysisLayer — annotation ownership
│   │           ├── musical_pattern.py  # MusicalPattern — abstract recurring idea
│   │           └── chord_annotation.py # ChordAnnotation — harmonic analysis
│   │
│   ├── music_elements/
│   │   └── instrument_matching.py  # DB registry; find_instrument_by_name(),
│   │                               # find_variant_for_instrument()
│   ├── parsers/
│   │   ├── base_parser.py
│   │   ├── musicxml.py             # MusicXMLParser — stateless, returns data
│   │   ├── musescore.py
│   │   └── parser_factory.py
│   │
│   ├── analysis/
│   │   └── part_section_builder.py # Detects recurring riffs → MusicalPattern + PartSection
│   │
│   └── utils/
│       └── logger.py
│
├── db/
│   ├── repository/
│   │   ├── save_functions.py       # save_work(), save_piece(), save_credit()…
│   │   └── load_functions.py       # load_work(), load_piece(), load_parts(), load_files()…
│   │
│   └── (SQL migrations live in ../../supabase/migrations/)
│
└── docs/
    ├── INSTRUMENTS.md      # Instrument / Part / SubPart / Variant system
    └── SCHEMA.md           # Full DB schema reference
```

---

## Ingestion Pipeline

```
just analyze path/to/score.musicxml
       │
       ├── parser_factory → MusicXMLParser
       │
       ├── parse_score()            → music21 Score object
       ├── extract_piece_metadata() → title, composer, key, time sig, tempo, duration
       └── extract_sub_parts()
               ├── Skip tablature staves (TabClef detection)
               ├── find_instrument_by_name()   → Instrument (DB registry)
               ├── find_variant_for_instrument() → InstrumentVariant (e.g. 'Electric')
               └── SubPart(piece_id, name, staff_count, musicxml_part_id,
                           instrument=…, instrument_variant=…)
                   # part_id is None here — resolved on DB save via create_sub_part()
```

---

## Database Overview

See [docs/SCHEMA.md](docs/SCHEMA.md) for the full schema reference.

| Domain | Key Tables |
|---|---|
| Library | `artist`, `work`, `work_artist`, `piece`, `credit`, `file` |
| Instrumentation | `instrument_family`, `instrument`, `instrument_variant`, `tuning` |
| Structure | `part`, `sub_part`, `section` |
| Genre | `genre` (self-referential tree) + `genre_descendants()` SQL function |
| Templates | `work_template`, `work_template_part` + `apply_work_template()` |
| Analysis | `analysis_layer`, `musical_pattern`, `part_section`, `chord_annotation` |

---

## Instrument System

See [docs/INSTRUMENTS.md](docs/INSTRUMENTS.md) for the full reference.

Instruments are stored as reference data in the DB — not as code classes. The Python registry is built lazily on first call from the `instrument` table and cached in memory.

```python
find_instrument_by_name("Electric Guitar")  # → Instrument(name='Guitar')
find_instrument_by_name("Gtr 1")            # → Instrument(name='Guitar')

find_variant_for_instrument(guitar, "Electric Guitar")  # → InstrumentVariant(name='Electric')
```

Key design: **`Guitar` is the instrument** — `acoustic`, `electric`, `classical`, `7-string` are variants. This avoids a combinatorial explosion of near-duplicate instrument rows while keeping the specificity where it's needed (on `SubPart.instrument_variant_id`).

---

## Parse service (used by the Swift app)

The Swift app owns the import pipeline (filename matching, find-or-create, Bunny upload, saving). This service only parses what Swift can't: MusicXML, MuseScore (`.mscz`) and MIDI. It never touches Supabase or Bunny.

```bash
just serve                          # local: uvicorn on :8000
docker build -t musicapp-parse .    # hosted: image includes the MuseScore CLI
```

| Endpoint | Description |
|---|---|
| `GET /health` | liveness check |
| `POST /parse` | multipart `file` → JSON: title, composer, key/time signature, tempo, duration, parts, rehearsal-mark sections |

Set `PARSE_API_KEY` to require an `X-API-Key` header. In the app, set `parseServiceURL` / `parseServiceKey` in `Secrets.swift` (template: `Secrets.swift.example`).

---

## Supported File Types

| Extension | SourceType |
|---|---|
| `.xml`, `.musicxml` | `musicxml` |
| `.mscz` | `musescore` |
| `.gp`, `.gpx`, `.gp5` | `guitar_pro` |
| `.mid`, `.midi` | `midi` |
| `.mp3`, `.wav`, `.flac` | `audio` |
| `.pdf` | `pdf_score` |
| `.mp4`, `.mkv` | `video` |
