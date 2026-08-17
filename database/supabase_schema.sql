-- Ministry House Mapping App — Supabase (Postgres) schema
-- See SCHEMA.md for rationale behind the design choices below.

create extension if not exists pgcrypto; -- for gen_random_uuid()

-- ============================================================
-- Admin-configurable lists
-- ============================================================

create table statuses (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  color text not null,          -- hex code, e.g. '#E53935' — used for the map marker
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table labels (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  color text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Seed a sensible starting set (matches Section 2.1/2.2 of the plan).
-- Safe to edit/reorder from the future admin screen.
--
-- IDs are fixed literals, not gen_random_uuid(), and MUST match the ones
-- hardcoded in AppDatabase._seedDefaultStatuses() (app/lib/data/local/
-- database.dart). Every device seeds these same rows locally on first
-- launch so it has a usable status list before ever reaching the network;
-- if the local and server copies got different random ids, a synced
-- house's status_id would fail the foreign key on push (server has no row
-- with that id), and pulling statuses would create duplicates instead of
-- updating the local seed. Fixed ids keep the two seeds pointing at "the
-- same row" from the start.
insert into statuses (id, name, color, sort_order) values
  ('11111111-1111-1111-1111-111111111101', 'Not Visited', '#9E9E9E', 0),
  ('11111111-1111-1111-1111-111111111102', 'Visited', '#42A5F5', 1),
  ('11111111-1111-1111-1111-111111111103', 'Interested', '#66BB6A', 2),
  ('11111111-1111-1111-1111-111111111104', 'Follow-up Needed', '#FFA726', 3),
  ('11111111-1111-1111-1111-111111111105', 'Regular Attendee', '#AB47BC', 4),
  ('11111111-1111-1111-1111-111111111106', 'Do Not Visit', '#E53935', 5);

insert into labels (name) values
  ('New Family'),
  ('Needs Prayer'),
  ('Bible Study Host');

-- ============================================================
-- Core data
-- ============================================================

create table houses (
  id uuid primary key default gen_random_uuid(),
  latitude double precision not null,
  longitude double precision not null,
  name text,
  status_id uuid not null references statuses(id),
  description text,

  created_by_name text not null,
  created_by_group text not null,
  created_at timestamptz not null default now(),
  updated_by_name text not null,
  updated_by_group text not null,
  updated_at timestamptz not null default now(),

  is_deleted boolean not null default false
);

create index houses_updated_at_idx on houses (updated_at);
create index houses_status_id_idx on houses (status_id);

create table house_labels (
  house_id uuid not null references houses(id) on delete cascade,
  label_id uuid not null references labels(id),
  primary key (house_id, label_id)
);

create table household_members (
  id uuid primary key default gen_random_uuid(),
  house_id uuid not null references houses(id) on delete cascade,
  full_name text not null,

  created_by_name text not null,
  created_by_group text not null,
  created_at timestamptz not null default now(),
  updated_by_name text not null,
  updated_by_group text not null,
  updated_at timestamptz not null default now(),

  is_deleted boolean not null default false
);

create index household_members_house_id_idx on household_members (house_id);
create index household_members_updated_at_idx on household_members (updated_at);

create table visits (
  id uuid primary key default gen_random_uuid(),
  house_id uuid not null references houses(id) on delete cascade,
  household_member_id uuid references household_members(id) on delete cascade, -- null = general house visit
  visit_date timestamptz not null,
  visited_by_name text not null,
  visited_by_group text not null,
  notes text,

  created_at timestamptz not null default now(), -- append-only: no updated_at/updated_by
  is_deleted boolean not null default false       -- soft-delete only, for correcting mistaken entries
);

create index visits_house_id_idx on visits (house_id);
create index visits_household_member_id_idx on visits (household_member_id);
create index visits_updated_at_idx on visits (created_at);

-- ============================================================
-- Keep updated_at honest on the server regardless of what the client sends
-- ============================================================

create or replace function set_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

create trigger houses_set_updated_at
  before update on houses
  for each row execute function set_updated_at();

create trigger household_members_set_updated_at
  before update on household_members
  for each row execute function set_updated_at();

-- ============================================================
-- Row Level Security
-- No login (Section 1/2.6) — access is gated only by possession of the
-- shared anon key, distributed with the app. Policies are intentionally
-- permissive; see SCHEMA.md "Security note" before tightening.
-- ============================================================

alter table statuses enable row level security;
alter table labels enable row level security;
alter table houses enable row level security;
alter table house_labels enable row level security;
alter table household_members enable row level security;
alter table visits enable row level security;

create policy "anon full access" on statuses for all using (true) with check (true);
create policy "anon full access" on labels for all using (true) with check (true);
create policy "anon full access" on houses for all using (true) with check (true);
create policy "anon full access" on house_labels for all using (true) with check (true);
create policy "anon full access" on household_members for all using (true) with check (true);
create policy "anon full access" on visits for all using (true) with check (true);

-- ============================================================
-- Auth & profiles
-- Real accounts (Supabase Auth, email + password) so a person's identity
-- can follow them across devices. Deliberately additive: houses/visits/etc.
-- above keep their original no-login, denormalized attribution model
-- (created_by_name/created_by_group) unchanged — a profile just supplies
-- the values that get written into those columns at record-creation time.
-- See SCHEMA.md "Authentication & profiles".
-- ============================================================

create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  group_number text not null,
  role text,
  phone text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger profiles_set_updated_at
  before update on profiles
  for each row execute function set_updated_at();

-- Creates the profiles row the moment the auth user is created, using the
-- metadata passed to supabase.auth.signUp(). Doing this server-side (rather
-- than a client-side insert right after signUp) avoids a race with email
-- confirmation: if "Confirm email" is on, the client has no session yet
-- when signUp() returns, so an authenticated insert from the app would be
-- rejected by RLS. A trigger runs regardless of confirmation state.
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, full_name, group_number, role)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', ''),
    coalesce(new.raw_user_meta_data->>'group_number', ''),
    new.raw_user_meta_data->>'role'
  );
  return new;
end;
$$ language plpgsql security definer set search_path = public;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

alter table profiles enable row level security;

-- Readable by any signed-in member (e.g. to show "added by" names); only
-- the owner can create/edit their own row.
create policy "profiles readable by authenticated users"
  on profiles for select
  to authenticated
  using (true);

create policy "profiles insert own row"
  on profiles for insert
  to authenticated
  with check (auth.uid() = id);

create policy "profiles update own row"
  on profiles for update
  to authenticated
  using (auth.uid() = id)
  with check (auth.uid() = id);

-- Avatar images (optional, uploaded best-effort on sync — see
-- SyncService._pushProfile in app/lib/data/remote/sync_service.dart).
-- Path convention: {user_id}/avatar.<ext>, so re-upload just overwrites.
insert into storage.buckets (id, name, public)
values ('avatars', 'avatars', true)
on conflict (id) do nothing;

create policy "avatar images are publicly readable"
  on storage.objects for select
  to public
  using (bucket_id = 'avatars');

create policy "users manage their own avatar"
  on storage.objects for all
  to authenticated
  using (
    bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text
  );
