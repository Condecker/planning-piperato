-- Vendor notes become separate dated entries in the existing notes table.
-- Safe to run more than once.

-- 1. A note can belong to a vendor (vendor_id), an event (event_id), or neither (general note).
alter table notes add column if not exists vendor_id text references vendors(id) on delete cascade;
create index if not exists notes_vendor_idx on notes(vendor_id);

-- 2. Each vendor's existing notes text becomes ONE entry, word for word.
--    Skipped if that exact entry is already there, so a second run adds nothing.
--    vendors.notes is left in place; the site just stops reading it.
insert into notes (body, vendor_id)
select v.notes, v.id
from vendors v
where coalesce(btrim(v.notes), '') <> ''
  and not exists (select 1 from notes n where n.vendor_id = v.id and n.body = v.notes);
