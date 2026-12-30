-- Split piece.played into per-instrument statuses (used for albums only).
alter table piece
  add column if not exists played_bass boolean not null default false,
  add column if not exists played_guitar boolean not null default false,
  add column if not exists played_guitar_solo boolean not null default false;

-- Carry over existing "played" pieces on albums as guitar.
update piece set played_guitar = true
where played = true
  and work_id in (select id from work where work_type = 'album');

-- The old column is no longer read by the app; drop it once you've verified the data.
-- alter table piece drop column played;
