-- LifeOS database. Paste into Supabase > SQL Editor and run. Run it again after an update.
-- Safe to run again: it creates only what is missing and deletes no data.

create or replace function public.touch_updated_at() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

create table if not exists public.profiles (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  currency text not null default 'INR',
  timezone text not null default 'Asia/Kolkata',
  week_start int not null default 1 check (week_start between 1 and 7),
  theme text not null default 'system' check (theme in ('system', 'light', 'dark')),
  hide_amounts boolean not null default false,
  privacy_mode boolean not null default false,
  summary_enabled boolean not null default true,
  summary_minute int not null default 480 check (summary_minute between 0 and 1439),
  last_summary_on date,
  quiet_enabled boolean not null default true,
  quiet_start int not null default 1320 check (quiet_start between 0 and 1439),
  quiet_end int not null default 420 check (quiet_end between 0 and 1439),
  last_backup_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  kind text not null check (kind in ('task', 'money', 'note')),
  name text not null check (length(trim(name)) > 0),
  color int not null default 0,
  sort int not null default 0,
  archived boolean not null default false,
  counts_spending boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.people (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  phone text not null default '',
  notes text not null default '',
  tags text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- A repeating task or payment. `template` holds the values each new occurrence starts with.
create table if not exists public.series (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  kind text not null check (kind in ('task', 'commitment')),
  rule jsonb not null,
  template jsonb not null default '{}',
  generated_to date,
  ended boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  title text not null check (length(trim(title)) > 0),
  description text not null default '',
  status text not null default 'not_started'
    check (status in ('not_started', 'in_progress', 'completed', 'cancelled')),
  priority int not null default 1 check (priority between 0 and 3),
  category_id uuid references public.categories on delete set null,
  due_on date,
  due_minute int check (due_minute between 0 and 1439),
  completed_at timestamptz,
  subtasks jsonb not null default '[]',
  tags text[] not null default '{}',
  person_ids uuid[] not null default '{}',
  reminders jsonb not null default '[]',
  series_id uuid references public.series on delete set null,
  occurrence_on date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (series_id, occurrence_on)
);

-- Money to pay or receive. Amounts are whole paise (or cents), never decimals.
create table if not exists public.commitments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  direction text not null check (direction in ('pay', 'receive')),
  title text not null check (length(trim(title)) > 0),
  amount bigint not null check (amount > 0),
  due_on date,
  category_id uuid references public.categories on delete set null,
  person_id uuid references public.people on delete set null,
  payee text not null default '',
  method text not null default '',
  notes text not null default '',
  counts_spending boolean not null default true,
  closed_as text check (closed_as in ('cancelled', 'written_off')),
  tags text[] not null default '{}',
  reminders jsonb not null default '[]',
  series_id uuid references public.series on delete set null,
  occurrence_on date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (series_id, occurrence_on)
);

-- A payment against a commitment, or a one-off expense when commitment_id is null.
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  commitment_id uuid references public.commitments on delete cascade,
  title text not null default '',
  amount bigint not null check (amount > 0),
  paid_on date not null,
  category_id uuid references public.categories on delete set null,
  person_id uuid references public.people on delete set null,
  method text not null default '',
  note text not null default '',
  tags text[] not null default '{}',
  reversed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.notes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  title text not null default '',
  content text not null default '',
  checklist jsonb not null default '[]',
  category_id uuid references public.categories on delete set null,
  tags text[] not null default '{}',
  person_ids uuid[] not null default '{}',
  pinned boolean not null default false,
  archived boolean not null default false,
  locked boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.important_dates (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  title text not null check (length(trim(title)) > 0),
  type text not null default 'custom'
    check (type in ('birthday', 'anniversary', 'appointment', 'renewal', 'custom')),
  on_date date not null,
  at_minute int check (at_minute between 0 and 1439),
  yearly boolean not null default false,
  year_known boolean not null default true,
  person_id uuid references public.people on delete set null,
  notes text not null default '',
  tags text[] not null default '{}',
  reminders jsonb not null default '[]',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.inbox_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  text text not null check (length(trim(text)) > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.links (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  from_type text not null,
  from_id uuid not null,
  to_type text not null,
  to_id uuid not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- Notifications waiting to be sent, worked out by the app from each record's reminders.
create table if not exists public.reminder_queue (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  parent_type text not null,
  parent_id uuid,
  remind_at timestamptz not null,
  title text not null,
  body text not null default '',
  snoozed boolean not null default false,
  sent_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);
create index if not exists reminder_queue_due on public.reminder_queue (remind_at) where sent_at is null;
create index if not exists reminder_queue_parent on public.reminder_queue (parent_id);

create table if not exists public.push_subscriptions (
  endpoint text primary key,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  p256dh text not null,
  auth text not null,
  device text not null default '',
  created_at timestamptz not null default now()
);

-- Version 2

alter table public.series add column if not exists generated_to date;
alter table public.profiles add column if not exists plan_version int not null default 0;
alter table public.categories add column if not exists budget bigint check (budget >= 0);

create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  amount bigint not null check (amount > 0),
  months int not null default 1 check (months between 1 and 12),
  active boolean not null default false,
  series_id uuid references public.series on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- expenses: [{t: title, amount: paise, by: who paid, for: [who shared]}], where a person is an id or "me".
create table if not exists public.outings (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  title text not null check (length(trim(title)) > 0),
  on_date date not null,
  person_ids uuid[] not null default '{}',
  expenses jsonb not null default '[]',
  notes text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

alter table public.commitments add column if not exists outing_id uuid references public.outings on delete set null;
alter table public.payments add column if not exists outing_id uuid references public.outings on delete set null;
-- Parts of one expense, such as the legs of a trip: [{t: title, a: paise}].
alter table public.payments add column if not exists parts jsonb;

-- ingredients: [{n: name, q: quantity for one person, u: unit}]
create table if not exists public.dishes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  meals text[] not null default '{}',
  ingredients jsonb not null default '[]',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- One dish for one meal. "bought" lists the ingredients already ticked off for it.
create table if not exists public.meal_plans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  on_date date not null,
  meal text not null check (meal in ('breakfast', 'lunch', 'dinner')),
  eating text not null default 'cook' check (eating in ('cook', 'out', 'skip')),
  dish_id uuid references public.dishes on delete cascade,
  servings int not null default 1 check (servings between 1 and 20),
  bought text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.grocery_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  bought boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- Gratitude, mood and journal for one day, encrypted in the browser.
create table if not exists public.diary (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  on_date date not null,
  data text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (user_id, on_date)
);

-- topics: [{t: title, k: track, w: weekday 1-7 or null, d: done}]
create table if not exists public.study_weeks (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  week_on date not null,
  suggested boolean not null default false,
  topics jsonb not null default '[]',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (user_id, week_on)
);

create table if not exists public.habits (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  target int not null default 1 check (target > 0),
  unit text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table if not exists public.habit_logs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  habit_id uuid not null references public.habits on delete cascade,
  on_date date not null,
  amount int not null default 0 check (amount >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (habit_id, on_date)
);

create table if not exists public.books (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  title text not null check (length(trim(title)) > 0),
  author text not null default '',
  pages int check (pages > 0),
  page int not null default 0 check (page >= 0),
  finished_on date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

-- Every table: only the signed-in owner can read or change a row.
do $$
declare t text;
begin
  foreach t in array array['profiles','categories','people','series','tasks','commitments','payments',
      'notes','important_dates','inbox_items','links','reminder_queue','push_subscriptions',
      'subscriptions','outings','dishes','meal_plans','grocery_items','diary','study_weeks','habits','habit_logs','books'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists owner_all on public.%I', t);
    execute format('create policy owner_all on public.%I for all to authenticated
      using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()))', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated, service_role', t);
    execute format('create index if not exists %I on public.%I (user_id)', t || '_user', t);
    if t <> 'push_subscriptions' then
      execute format('drop trigger if exists touch on public.%I', t);
      execute format('create trigger touch before update on public.%I
        for each row execute function public.touch_updated_at()', t);
    end if;
  end loop;
end $$;

-- Deletes the signed-in user's records but keeps the account, settings and devices.
create or replace function public.delete_all_data() returns void
language plpgsql security invoker set search_path = '' as $$
declare t text;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  foreach t in array array['habit_logs','habits','books','study_weeks','diary','grocery_items','meal_plans','dishes',
      'subscriptions','reminder_queue','links','inbox_items','important_dates','notes','payments',
      'commitments','outings','tasks','series','people','categories'] loop
    execute format('delete from public.%I where user_id = auth.uid()', t);
  end loop;
end $$;

-- Replaces all records with a backup. One transaction: if any row fails, nothing changes.
create or replace function public.restore_backup(data jsonb) returns void
language plpgsql security invoker set search_path = '' as $$
declare t text;
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  if jsonb_typeof(data) is distinct from 'object' then raise exception 'Not a LifeOS backup'; end if;
  perform public.delete_all_data();
  foreach t in array array['categories','people','series','tasks','outings','commitments','payments','notes',
      'important_dates','inbox_items','links','subscriptions','dishes','meal_plans','grocery_items','diary',
      'study_weeks','habits','habit_logs','books'] loop
    execute format(
      'insert into public.%1$I select r.* from jsonb_array_elements(coalesce($1, ''[]''::jsonb)) e,
         lateral jsonb_populate_record(null::public.%1$I, e || jsonb_build_object(''user_id'', auth.uid())) r', t)
      using data -> t;
  end loop;
end $$;

revoke execute on function public.delete_all_data() from public, anon;
revoke execute on function public.restore_backup(jsonb) from public, anon;
grant execute on function public.delete_all_data() to authenticated;
grant execute on function public.restore_backup(jsonb) to authenticated;
