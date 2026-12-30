-- Discover: accent/case-insensitive album search, and removal of the
-- `archived` column. Run once in the Supabase SQL editor, AFTER installing the
-- app build that no longer reads or writes `archived` (an older build would
-- fail to load once the column is gone).
-- The app calls the function via supabase.schema("discover").rpc("search_albums", ...).

create extension if not exists unaccent with schema extensions;

-- Replace the previous version (it took `include_archived`).
drop function if exists discover.search_albums(text, text, boolean, integer, integer);

create or replace function discover.search_albums(
    search text,
    genre_filter text,
    sort text default 'title',          -- 'title' | 'recentlyAdded'
    row_offset integer default 0,
    row_limit integer default 100
)
returns setof discover.albums
language sql
stable
set search_path = discover, extensions, pg_temp
as $$
    with q as (
        -- Escape LIKE wildcards in the user's text, then fold accents/case.
        select '%' || lower(unaccent(
            replace(replace(replace(search, '\', '\\'), '%', '\%'), '_', '\_')
        )) || '%' as pattern
    )
    select a.*
    from discover.albums a, q
    where (genre_filter is null or a.genre = genre_filter)
      and (
            lower(unaccent(a.title))                     like q.pattern
         or lower(unaccent(coalesce(a.artist,   '')))    like q.pattern
         or lower(unaccent(coalesce(a.director, '')))    like q.pattern
         or lower(unaccent(coalesce(a.author,   '')))    like q.pattern
      )
    order by
        case when sort = 'recentlyAdded' then a.created_at end desc nulls last,
        case when sort = 'recentlyAdded' then a.notion_created_at end desc nulls last,
        a.title
    offset row_offset
    limit row_limit
$$;

grant execute on function discover.search_albums(text, text, text, integer, integer)
    to authenticated;

-- The archived flag is no longer used anywhere.
alter table discover.albums drop column if exists archived;
