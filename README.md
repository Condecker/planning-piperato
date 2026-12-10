# Planning Piperato

Private wedding planner for Claudia & Brian. Single-page app, no build step. Data lives in Supabase (Postgres) so both phones/laptops stay in sync.

## Repo layout

| File | What it is |
| --- | --- |
| `index.html` | The whole app: UI, logic, Supabase wiring, login gate. Edit this to change anything. |
| `supabase-schema.sql` | Tables + row-level security + realtime publication. **Run first** in the Supabase SQL editor. |
| `supabase-seed.sql` | All the defaults (76 guests, 18 rooms, 21 vendors, 16 tasks, timeline, payments, budget config). **Run second.** |
| `HANDOFF.md` | Original design/context doc. Keep for reference. |

---

## First-time setup

### 1 · Create the Supabase project

1. Go to <https://supabase.com>, sign up / log in, click **New project**.
2. Name it `planning-piperato` (or whatever). Pick a strong DB password (you won't need it day-to-day but Supabase makes you set one). Region: pick something close — `East US` or `EU West`.
3. Wait ~2 minutes for it to provision.

### 2 · Run the SQL

In the Supabase dashboard sidebar, click **SQL editor → New query**.

1. Copy the entire contents of `supabase-schema.sql` into the editor. Click **Run**. You should see "Success. No rows returned."
2. Clear the editor. Copy the entire contents of `supabase-seed.sql` in. Click **Run**. It'll insert all the defaults in a single transaction.
3. Sanity check: sidebar → **Table editor** → click `guests`. You should see 76 rows. `rooms` should have 18. `vendors` should have 21.

### 3 · Set up auth (two accounts, no public signup)

1. Sidebar → **Authentication → Providers**. Confirm **Email** is enabled. Turn **off** "Confirm email" (private tool, no verification loop). Save.
2. Sidebar → **Authentication → Sign In / Providers** (or **Settings** on older UIs). Set **Allow new users to sign up** to **off**. Save.
3. Sidebar → **Authentication → Users → Add user → Create new user**. Do this twice:
   - Claudia's email + a password
   - Brian's email + a password

   (You can also let each other set a password later via **Send magic link** or password reset — for a private tool with two people, just pick passwords and share them in 1Password or similar.)

### 4 · Get the API keys

Sidebar → **Project Settings → API**. Copy:

- **Project URL** — looks like `https://abcdefgh.supabase.co`
- **anon public** key — a long JWT-looking string

The anon key is safe to commit and ship in client-side JS: row-level security is on and public signup is off, so only the two accounts you just created can read or write anything.

### 5 · Paste them into `index.html`

Open `index.html`, find near the top of the `<script>` block (around line 5–6 of the script):

```js
const SUPABASE_URL      = 'https://YOUR-PROJECT-REF.supabase.co';
const SUPABASE_ANON_KEY = 'YOUR-ANON-PUBLIC-KEY';
```

Replace both values with what you copied. Save the file.

### 6 · Try it locally

Just double-click `index.html` and open it in a browser. You should see the sign-in modal. Sign in with one of the two accounts. The app loads with all the seeded data.

Open it in a second browser or on your phone (Ava's laptop, etc.), sign in with the other account, and try editing something — the other tab should update within a second (realtime is on).

---

## Deploy to Netlify

### First deploy

1. Push this folder to a GitHub repo:
   ```bash
   cd ~/planning-piperato
   git add .
   git commit -m "Initial planning-piperato"
   gh repo create planning-piperato --private --source=. --push
   # or if you're not using gh: create the repo on github.com, then
   # git remote add origin git@github.com:YOUR-USERNAME/planning-piperato.git
   # git branch -M main
   # git push -u origin main
   ```
2. Go to <https://app.netlify.com> → **Add new site → Import an existing project → GitHub**.
3. Pick `planning-piperato`. Build settings: **leave everything blank** (no build command, publish directory = `.` or blank). Click **Deploy**.
4. Netlify gives you a URL like `some-name.netlify.app`. Open it, sign in, done.
5. (Optional) **Site settings → Domain management** → add a custom domain.

### Subsequent deploys

Push to `main` and Netlify auto-deploys. That's it.

```bash
git add index.html
git commit -m "tweak room capacity"
git push
```

---

## Features v2 migration (deadlines, RSVPs, events, documents, day planner)

Run `supabase-features-v2.sql` once in the Supabase SQL editor **before** deploying the matching `index.html`. It is idempotent and never overwrites values edited in the app. It:

- turns checklist offsets into real due dates, adds owners, and seeds the known venue/photographer deadlines;
- gives payments amounts, currencies, due and paid dates;
- adds `events`, `rsvps`, `event_vendors`, `documents`, `day_plans`, `day_items` (with RLS, realtime and view-only read);
- adds vendor budget / quote / quote history, and `vendor_id` + `event_id` on Actuals;
- copies the old weekend timeline into `day_items` (the old `timeline_*` tables are left in place but no longer used).

If the app loads before the migration has run, it shows a banner and keeps every existing tab working.

## How persistence works

- **In-memory arrays** (`guests`, `rooms`, `vstate`, `tasks`, `timeline`, `payState`, `state`) are the working source of truth. The UI renders from them.
- Each mutation site calls a specific `saveX()` / `deleteX()` helper defined at the top of the script, which upserts to Supabase in the background.
- On load (after sign-in), `hydrate()` selects every table and repopulates the arrays, then re-renders.
- Realtime subscriptions listen on all tables. When any change fires, the app re-hydrates and re-renders — that's how the "both devices stay in sync" behavior works.
- The budget config (menu tier, checkin date, guest count, presets, etc.) persists to a single JSONB row in the `settings` table.

## Gotchas

- **Don't run the seed twice on the same fresh project.** It uses `on conflict do nothing`, so re-running is a no-op for existing rows — but the timeline-items insert is guarded by `where not exists (select 1 from timeline_items)`, meaning it only seeds items on a truly empty table. Fine in practice; just noting it.
- **If you fork the schema or add a table**, remember to (a) enable RLS on it, (b) add the "authenticated full access" policy, (c) add it to the `supabase_realtime` publication if you want live updates.
- **The anon key rotates if you regenerate it in Supabase.** If you ever do that, update `index.html` and redeploy.
- **Local file:// won't do realtime.** If you open `index.html` by double-clicking, sign-in works but realtime WebSockets may not (browser security). Not a problem on Netlify — https origin, all good.

## Adding a third person later

1. Supabase dashboard → **Authentication → Users → Add user → Create new user**.
2. Share the URL + email + password. That's it. RLS lets any authenticated user read/write; no other config needed.

### Plan tags migration

Run `supabase-plan-tags.sql` once in the Supabase SQL editor. It adds `tasks.vendor_id` and `payments.event_id` so Plan to-dos and payments can be tagged with an event and/or a vendor. Until it is run, the tag buttons stay hidden and everything else keeps working.

### Hub pages migration (decisions + photos)

Run `supabase-hubs.sql` once in the Supabase SQL editor. It creates the `decisions` and `photos` tables (anon can view, signed-in can edit), adds them to realtime, and creates the public `planning-photos` storage bucket with upload/delete limited to signed-in users. Until it is run, the Decisions and Photos sections on event and vendor pages say so and everything else keeps working.

### Vendor notes as dated entries (`supabase-vendor-notes.sql`)

Run `supabase-vendor-notes.sql` once. It adds `notes.vendor_id` and copies each vendor's old `vendors.notes` text into ONE `notes` row for that vendor, word for word (re-running adds nothing). Vendor cards and vendor pages then show a list of dated entries (newest first) with an add box, click-to-edit and per-entry delete; event pages use the same list via `event_id`. The Notes tab shows general and event notes as before, not vendor notes. `vendors.notes` stays in the database but the site stops reading it once the column exists; until then the old text box remains.

### Travel page + all dollars (`supabase-travel-dollars.sql`)

Run `supabase-travel-dollars.sql` once. It creates `travel_sections` and `travel_items` (anon can view, signed-in can edit, realtime) and adds `line_items.payment_key`, which links an Actuals expense to the Plan payment it came from. The first signed-in visit seeds the Travel page from the old hardcoded guide; until the script is run, the old guide shows read-only.

Everything is in dollars. The first signed-in visit after this change runs a one-time switch: it freezes the day's EUR→USD rate in settings (`usdRate`), converts every euro amount (payments, expenses, quotes, event money) to dollars, moves vendor-card deposit/balance amounts into Plan payments tagged to that vendor, and keeps any old vendor-card budget as a quote. Category budgets live only on the Budget tab. Amastuola's brochure prices in the calculator stay euro-based internally and show in dollars at the frozen rate.
