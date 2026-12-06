-- ============================================================
-- MIGRATION 015 — Let signed-in users read instruments
--
-- Symptom: the score tiles show "PDF Score" in white for every file, although
-- file.instrument_id is filled in. The app loads files with the instrument joined
-- (instrument(*, instrument_family(*))); when the joined table cannot be read by the
-- signed-in role, PostgREST returns the join as null and the name and colour are lost.
-- An anonymous request can read the instruments, which points at a role-specific
-- policy or grant.
--
-- This adds an open read policy for both roles on the instrument tables. Single-user
-- app, same pattern as migration 010. Safe to run more than once.
--
-- To check the cause first (optional), run:
--   select tablename, policyname, roles, cmd
--   from pg_policies
--   where schemaname = 'music' and tablename in ('instrument', 'instrument_family');
-- ============================================================

BEGIN;

SET LOCAL search_path TO music, public;

alter table instrument enable row level security;
drop policy if exists "Read instrument" on instrument;
create policy "Read instrument" on instrument for select to anon, authenticated using (true);
grant select on instrument to anon, authenticated;

alter table instrument_family enable row level security;
drop policy if exists "Read instrument_family" on instrument_family;
create policy "Read instrument_family" on instrument_family for select to anon, authenticated using (true);
grant select on instrument_family to anon, authenticated;

COMMIT;
