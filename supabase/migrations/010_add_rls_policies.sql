-- ============================================================
-- MIGRATION 010 — Row-Level Security for new tables
--
-- Permissive policies for a single-user app.
-- Tighten (e.g. scope to auth.uid()) if multi-user access is needed.
--
-- Covers tables added in migrations 006–009:
--   006: instrument_variant
--   007: genre
--   008: work_template, work_template_part
--   009: work_artist, credit
-- ============================================================


-- ── instrument_variant ───────────────────────────────────────

alter table instrument_variant enable row level security;

drop policy if exists "Allow all on instrument_variant" on instrument_variant;
create policy "Allow all on instrument_variant"
    on instrument_variant for all using (true) with check (true);

grant all on instrument_variant to anon, authenticated;


-- ── genre ────────────────────────────────────────────────────

alter table genre enable row level security;

drop policy if exists "Allow all on genre" on genre;
create policy "Allow all on genre"
    on genre for all using (true) with check (true);

grant all on genre to anon, authenticated;


-- ── work_template ────────────────────────────────────────────

alter table work_template enable row level security;

drop policy if exists "Allow all on work_template" on work_template;
create policy "Allow all on work_template"
    on work_template for all using (true) with check (true);

grant all on work_template to anon, authenticated;


-- ── work_template_part ───────────────────────────────────────

alter table work_template_part enable row level security;

drop policy if exists "Allow all on work_template_part" on work_template_part;
create policy "Allow all on work_template_part"
    on work_template_part for all using (true) with check (true);

grant all on work_template_part to anon, authenticated;


-- ── work_artist ──────────────────────────────────────────────

alter table work_artist enable row level security;

drop policy if exists "Allow all on work_artist" on work_artist;
create policy "Allow all on work_artist"
    on work_artist for all using (true) with check (true);

grant all on work_artist to anon, authenticated;


-- ── credit ───────────────────────────────────────────────────

alter table credit enable row level security;

drop policy if exists "Allow all on credit" on credit;
create policy "Allow all on credit"
    on credit for all using (true) with check (true);

grant all on credit to anon, authenticated;
