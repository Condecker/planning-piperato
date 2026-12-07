-- ============================================================
-- Planning Piperato · features v2
--   1 · Deadline engine (dated checklist + payments)
--   2 · RSVP layer (per-guest, per-event)
--   3 · Budget vs actuals (vendor budget / quote / actual)
--   4 · Contract + document links
--   5 · Events
--   6 · Day-by-day planner (timeline migrated into day_items)
--
-- Run once in the Supabase SQL editor BEFORE deploying the matching
-- index.html. Idempotent: safe to run again; seeds never overwrite
-- anything you have already edited in the app.
-- ============================================================

-- ─────────────────────────────────────────────
-- 5 · events (created first: other tables reference it)
-- ─────────────────────────────────────────────
create table if not exists events (
  id                 text primary key,          -- slug: day1 | wedding | day3 | …
  name               text not null,
  date               date,                      -- null = date TBD
  start_time         time,
  end_time           time,
  venue_note         text,
  description        text,
  budget_amount      numeric(12,2),
  budget_currency    text not null default 'EUR',
  pp_price           numeric(10,2),             -- venue per-person price (minimums block)
  min_guests         int,                       -- venue minimum headcount
  fb_minimum         numeric(12,2),             -- exclusivity minimum F&B spend
  minimums_currency  text not null default 'EUR',
  position           int,
  created_at         timestamptz not null default now()
);

insert into events (id, name, date, venue_note, description, pp_price, min_guests, fb_minimum, position) values
  ('day1', 'Day 1 · Welcome Pizza Party', '2028-06-09', 'Masseria Amastuola',
   'Welcome night. Pizza party at €60 per person, minimum 50 guests, water included. Restaurant exclusivity for the day needs a €4,000 minimum food & beverage spend.',
   60, 50, 4000, 0),
  ('wedding', 'Wedding Day', '2028-06-10', 'Masseria Amastuola',
   'The wedding: ceremony, aperitif, dinner and party. Contract guarantees 70 adult covers.',
   null, 70, null, 1),
  ('day3', 'Day 3 · Pool Party / Farewell Brunch', '2028-06-11', 'Masseria Amastuola',
   'Farewell pool party and brunch at €40 per person, minimum 35 guests. Exclusivity for the day needs a €4,000 minimum spend.',
   40, 35, 4000, 2),
  ('bridal-shower', 'Bridal Shower', null, null, null, null, null, null, 3),
  ('bachelorette',  'Bachelorette',  null, null, null, null, null, null, 4),
  ('bachelor',      'Bachelor Party', null, null, null, null, null, null, 5)
on conflict (id) do nothing;

-- ─────────────────────────────────────────────
-- 1 · checklist: real due dates + owner + event scope
-- ─────────────────────────────────────────────
alter table tasks add column if not exists owner    text;
alter table tasks add column if not exists event_id text references events(id) on delete set null;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'tasks_owner_check') then
    alter table tasks add constraint tasks_owner_check check (owner in ('Claudia','Brian','Both'));
  end if;
end $$;

-- Offsets ("N days before check-in") become real dates, using the check-in
-- date saved on the Budget tab (2028-06-09 if none).
update tasks t
   set due_date = coalesce((select (data->>'checkin')::date from settings where id = 1), date '2028-06-09') - t.before_days
 where t.due_date is null and t.before_days is not null;

-- Known deadlines (data, not UI copy)
insert into tasks (id, label, due_date, done, position)
select (select coalesce(max(id),0)+1 from tasks), 'Confirm Annex A extras with Amastuola', date '2028-02-01', false,
       (select coalesce(max(position),0)+1 from tasks)
 where not exists (select 1 from tasks where label = 'Confirm Annex A extras with Amastuola');

-- The existing "Confirm final guest numbers" item becomes the dated venue deadline
update tasks set label = 'Final guest count due to venue', due_date = date '2028-05-27', event_id = 'wedding'
 where label = 'Confirm final guest numbers';
insert into tasks (id, label, due_date, done, position, event_id)
select (select coalesce(max(id),0)+1 from tasks), 'Final guest count due to venue', date '2028-05-27', false,
       (select coalesce(max(position),0)+1 from tasks), 'wedding'
 where not exists (select 1 from tasks where label = 'Final guest count due to venue');

-- ─────────────────────────────────────────────
-- 3/4 · vendors: budget, quote, quote history + seeded vendors
-- ─────────────────────────────────────────────
alter table vendors add column if not exists budgeted_amount numeric(12,2);
alter table vendors add column if not exists budget_currency text default 'EUR';
alter table vendors add column if not exists quoted_amount   numeric(12,2);
alter table vendors add column if not exists quoted_currency text default 'EUR';
alter table vendors add column if not exists quotes          jsonb not null default '[]'::jsonb;  -- [{amount,currency,date,note}]

insert into vendors (id, category, name, contact, status, notes, quoted_amount, quoted_currency, quotes) values
  ('venue-masseria-amastuola', 'Venue', 'Masseria Amastuola', 'Contrada Ceramelli, 74015 Crispiano TA', 'booked', '',
   38950, 'EUR', '[{"amount":38950,"currency":"EUR","date":null,"note":"Contracted total"}]'::jsonb),
  ('photography-eliza-harrison', 'Photography', 'Eliza Harrison', '', 'booked', '', null, 'EUR', '[]'::jsonb)
on conflict (id) do nothing;

-- ─────────────────────────────────────────────
-- 1 · payments: dated, priced records
-- ─────────────────────────────────────────────
alter table payments add column if not exists label     text;
alter table payments add column if not exists amount    numeric(12,2);   -- null = variable / computed
alter table payments add column if not exists currency  text not null default 'EUR';
alter table payments add column if not exists due_date  date;
alter table payments add column if not exists paid_date date;
alter table payments add column if not exists note      text;
alter table payments add column if not exists position  int;
alter table payments add column if not exists vendor_id text references vendors(id) on delete set null;

update payments set label = 'Deposit', amount = 5000, currency = 'EUR', note = 'At booking',
       vendor_id = 'venue-masseria-amastuola', position = 0
 where key = 'deposit' and label is null;
update payments set label = 'Hotel exclusivity balance', amount = null, currency = 'EUR', due_date = date '2028-05-10',
       note = 'Variable: reduced by guest room payments', vendor_id = 'venue-masseria-amastuola', position = 1
 where key = 'exclusivity' and label is null;
update payments set label = 'Venue balance', amount = 11450, currency = 'EUR', due_date = date '2028-05-27',
       note = '+ extras', vendor_id = 'venue-masseria-amastuola', position = 2
 where key = 'reception' and label is null;
update payments set label = 'Final venue balance at check-in', amount = null, currency = 'EUR', due_date = date '2028-06-12',
       note = 'Extras, settled on site', vendor_id = 'venue-masseria-amastuola', position = 4
 where key = 'extras' and label is null;
insert into payments (key, paid, label, amount, currency, due_date, note, vendor_id, position) values
  ('eliza-balance', false, 'Eliza Harrison · photography balance', 6300, 'EUR', date '2028-05-27', null,
   'photography-eliza-harrison', 3)
on conflict (key) do nothing;

-- ─────────────────────────────────────────────
-- 3/5 · actuals: link to a vendor and/or an event
-- ─────────────────────────────────────────────
alter table line_items add column if not exists vendor_id text references vendors(id) on delete set null;
alter table line_items add column if not exists event_id  text references events(id)  on delete set null;

-- Tag the three existing deposits (only if still untagged)
update line_items set vendor_id = 'venue-masseria-amastuola'   where vendor_id is null and category = 'venue';
update line_items set vendor_id = 'photography-eliza-harrison' where vendor_id is null and category = 'photo';
update line_items set vendor_id = 'band-dj-alex-sisto-dj'      where vendor_id is null and category = 'music'
   and exists (select 1 from vendors where id = 'band-dj-alex-sisto-dj');

-- ─────────────────────────────────────────────
-- 2 · RSVP layer
-- ─────────────────────────────────────────────
alter table guests add column if not exists meal_choice text;
alter table guests add column if not exists stay        text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'guests_stay_check') then
    alter table guests add constraint guests_stay_check check (stay in ('on_site','off_site','not_staying'));
  end if;
end $$;

create table if not exists rsvps (
  guest_id   bigint not null references guests(id) on delete cascade,
  event_id   text   not null references events(id) on delete cascade,
  status     text   not null default 'invited' check (status in ('invited','attending','declined','no_reply')),
  updated_at timestamptz not null default now(),
  primary key (guest_id, event_id)
);

-- First run only: everyone not marked "no" is invited to the three weekend events
insert into rsvps (guest_id, event_id, status)
select g.id, e.id, 'invited'
  from guests g cross join (values ('day1'), ('wedding'), ('day3')) as e(id)
 where g.status <> 'no'
   and not exists (select 1 from rsvps);

-- ─────────────────────────────────────────────
-- 5 · event ↔ vendor links, event-scoped notes
-- ─────────────────────────────────────────────
create table if not exists event_vendors (
  event_id  text not null references events(id)  on delete cascade,
  vendor_id text not null references vendors(id) on delete cascade,
  primary key (event_id, vendor_id)
);
insert into event_vendors (event_id, vendor_id)
select 'wedding', v.id from vendors v
 where v.id in ('venue-masseria-amastuola', 'photography-eliza-harrison', 'band-dj-alex-sisto-dj')
on conflict do nothing;

alter table notes add column if not exists event_id text references events(id) on delete set null;

-- ─────────────────────────────────────────────
-- 4 · documents (links only; vendor- or event-level)
-- ─────────────────────────────────────────────
create table if not exists documents (
  id         uuid primary key default gen_random_uuid(),
  vendor_id  text references vendors(id) on delete cascade,
  event_id   text references events(id)  on delete cascade,
  label      text not null,
  url        text,                          -- null until the link is pasted in
  kind       text not null default 'other' check (kind in ('contract','proposal','invoice','receipt','other')),
  signed     boolean not null default false, -- contracts only: drives the filled chip
  position   int,
  created_at timestamptz not null default now()
);

insert into documents (vendor_id, label, kind, signed, position)
select x.vendor_id, x.label, x.kind, x.signed, x.position
  from (values
    ('venue-masseria-amastuola',   'Contract',                    'contract', true,  0),
    ('venue-masseria-amastuola',   'Annex A',                     'other',    false, 1),
    ('venue-masseria-amastuola',   'Annex B',                     'other',    false, 2),
    ('photography-eliza-harrison', 'Contract',                    'contract', true,  0),
    ('photography-eliza-harrison', 'Invoice LLM_int_0045',        'invoice',  false, 1),
    ('band-dj-alex-sisto-dj',      'Base-services agreement',     'contract', false, 0)
  ) as x(vendor_id, label, kind, signed, position)
 where exists (select 1 from vendors v where v.id = x.vendor_id)
   and not exists (select 1 from documents d where d.vendor_id = x.vendor_id and d.label = x.label);

-- ─────────────────────────────────────────────
-- 6 · day planner (replaces timeline_days / timeline_items)
-- ─────────────────────────────────────────────
create table if not exists day_plans (
  id       uuid primary key default gen_random_uuid(),
  date     date not null unique,
  title    text,
  position int
);

create table if not exists day_items (
  id         uuid primary key default gen_random_uuid(),
  day_id     uuid not null references day_plans(id) on delete cascade,
  time       time,                         -- used for ordering
  time_label text,                         -- free-text label ("Morning", "From 4 PM"); shown when set
  end_time   time,
  title      text,
  detail     text,
  location   text,
  people     text[] not null default '{}',
  vendor_id  text references vendors(id) on delete set null,
  type       text not null default 'timeline' check (type in ('timeline','vendor_call','task','travel','note')),
  done       boolean not null default false,
  task_id    bigint references tasks(id) on delete set null,   -- mirrored onto an event checklist
  position   int
);

-- Copy the weekend timeline across once (day 0 = check-in date)
insert into day_plans (date, title, position)
select coalesce((select (data->>'checkin')::date from settings where id = 1), date '2028-06-09') + d.id, d.label, d.position
  from timeline_days d
on conflict (date) do nothing;

insert into day_items (day_id, time_label, title, type, position)
select p.id, i.time_label, i.activity, 'timeline', i.position
  from timeline_items i
  join timeline_days d on d.id = i.day_id
  join day_plans p on p.date = coalesce((select (data->>'checkin')::date from settings where id = 1), date '2028-06-09') + d.id
 where not exists (select 1 from day_items);

-- ─────────────────────────────────────────────
-- RLS, realtime and view-only read access for the new tables
-- ─────────────────────────────────────────────
do $$
declare t text;
begin
  foreach t in array array['events','rsvps','event_vendors','documents','day_plans','day_items']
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
