-- ============================================================
-- Planning Piperato · Daybook link
--
-- One small row holding the Home tab's "Left to pay" number (the whole
-- budget minus Actuals), with the budget and the spend it came from.
-- The app saves it whenever the number changes. Daybook, Claudia's
-- daily dashboard, reads it to set the wedding fund goal.
--
-- Signed-in users can write it. Anyone with the anon key can read it,
-- the same as the other tables under supabase-view-only.sql.
-- Run once in the Supabase SQL editor. Safe to re-run.
-- ============================================================

create table if not exists daybook_summary (
  id              int primary key default 1 check (id = 1),
  budget_usd      numeric(12,2) not null,
  spent_usd       numeric(12,2) not null,
  left_to_pay_usd numeric(12,2) not null,
  updated_at      timestamptz not null default now()
);

alter table daybook_summary enable row level security;

drop policy if exists "authenticated full access" on daybook_summary;
create policy "authenticated full access" on daybook_summary
  for all to authenticated using (true) with check (true);

drop policy if exists "anon can view" on daybook_summary;
create policy "anon can view" on daybook_summary
  for select to anon using (true);

grant select on daybook_summary to anon;
grant select, insert, update on daybook_summary to authenticated;
