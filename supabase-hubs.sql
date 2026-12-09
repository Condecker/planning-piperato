-- Hub pages: decisions log + photos (tables, RLS, realtime, storage bucket).
-- Safe to run more than once.

-- ─────────────────────────────────────────────
-- 1 · decisions: closed facts the plan depends on. Exactly one owner (event or vendor).
-- ─────────────────────────────────────────────
create table if not exists decisions (
  id          uuid primary key default gen_random_uuid(),
  event_id    text references events(id)  on delete cascade,
  vendor_id   text references vendors(id) on delete cascade,
  text        text not null,
  decided_on  date not null default current_date,
  created_at  timestamptz not null default now(),
  author      text,
  constraint decisions_one_owner check ((event_id is null) <> (vendor_id is null))
);
create index if not exists decisions_event_idx  on decisions(event_id);
create index if not exists decisions_vendor_idx on decisions(vendor_id);

-- ─────────────────────────────────────────────
-- 2 · photos: inspiration / reference images. Uploaded files live in the
--     planning-photos bucket (storage_path set); pasted links have storage_path null.
-- ─────────────────────────────────────────────
create table if not exists photos (
  id            uuid primary key default gen_random_uuid(),
  event_id      text references events(id)  on delete cascade,
  vendor_id     text references vendors(id) on delete cascade,
  storage_path  text,
  url           text not null,
  caption       text,
  created_at    timestamptz not null default now(),
  author        text,
  constraint photos_one_owner check ((event_id is null) <> (vendor_id is null))
);
create index if not exists photos_event_idx  on photos(event_id);
create index if not exists photos_vendor_idx on photos(vendor_id);

-- ─────────────────────────────────────────────
-- 2b · category tags: tag a to-do / payment / expense / day item with a vendor
--      category ("Florist") before anyone in that category is booked.
-- ─────────────────────────────────────────────
alter table tasks      add column if not exists vendor_category text;
alter table payments   add column if not exists vendor_category text;
alter table line_items add column if not exists vendor_category text;
alter table day_items  add column if not exists vendor_category text;

-- ─────────────────────────────────────────────
-- 3 · RLS (anon can view, signed-in can do everything) + realtime
-- ─────────────────────────────────────────────
do $$
declare t text;
begin
  foreach t in array array['decisions','photos']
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

-- ─────────────────────────────────────────────
-- 4 · Storage: public bucket planning-photos.
--     Anyone can view (public URLs); only signed-in users can upload, change or delete.
-- ─────────────────────────────────────────────
do $$
begin
  if exists (select 1 from information_schema.schemata where schema_name = 'storage') then
    insert into storage.buckets (id, name, public)
    values ('planning-photos', 'planning-photos', true)
    on conflict (id) do update set public = true;

    if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='planning-photos read') then
      create policy "planning-photos read" on storage.objects for select to anon, authenticated using (bucket_id = 'planning-photos');
    end if;
    if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='planning-photos insert') then
      create policy "planning-photos insert" on storage.objects for insert to authenticated with check (bucket_id = 'planning-photos');
    end if;
    if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='planning-photos update') then
      create policy "planning-photos update" on storage.objects for update to authenticated using (bucket_id = 'planning-photos') with check (bucket_id = 'planning-photos');
    end if;
    if not exists (select 1 from pg_policies where schemaname='storage' and tablename='objects' and policyname='planning-photos delete') then
      create policy "planning-photos delete" on storage.objects for delete to authenticated using (bucket_id = 'planning-photos');
    end if;
  end if;
end $$;
