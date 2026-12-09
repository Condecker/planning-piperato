-- Travel page you can edit + the "paid on the Plan → logged in Actuals" link.
-- Safe to run more than once.

-- 1. Travel page: sections (e.g. "Nearest airports") holding cards (e.g. "Brindisi (BDS)").
create table if not exists travel_sections (
  id          uuid primary key default gen_random_uuid(),
  title       text not null default '',
  intro       text,
  position    integer not null default 0,
  created_at  timestamptz not null default now()
);
create table if not exists travel_items (
  id          uuid primary key default gen_random_uuid(),
  section_id  uuid not null references travel_sections(id) on delete cascade,
  title       text not null default '',
  meta        text,
  detail      text,
  url         text,
  position    integer not null default 0,
  created_at  timestamptz not null default now()
);
create index if not exists travel_items_section_idx on travel_items(section_id);

-- 2. An Actuals expense remembers which Plan payment it came from, so un-ticking
--    "paid" can take the expense back out.
alter table line_items add column if not exists payment_key text;

do $$
declare t text;
begin
  foreach t in array array['travel_sections','travel_items']
  loop
    execute format('alter table %I enable row level security;', t);
    if not exists (select 1 from pg_policies where schemaname='public' and tablename=t and policyname='authenticated full access') then
      execute format('create policy "authenticated full access" on %I for all to authenticated using (true) with check (true);', t);
    end if;
    execute format('drop policy if exists "anon can view" on %I;', t);
    execute format('create policy "anon can view" on %I for select to anon using (true);', t);
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
      execute format('alter publication supabase_realtime add table %I;', t);
    end if;
  end loop;
end $$;
