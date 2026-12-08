-- ============================================================
-- Planning Piperato · Plan tab tags
-- Lets checklist to-dos and payments be tagged with an event and/or
-- a vendor (to-dos already had event_id; payments already had vendor_id).
-- Idempotent: safe to run more than once.
-- ============================================================
alter table tasks    add column if not exists vendor_id text references vendors(id) on delete set null;
alter table payments add column if not exists event_id  text references events(id)  on delete set null;
