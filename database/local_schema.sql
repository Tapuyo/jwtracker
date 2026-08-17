-- Ministry House Mapping App — local SQLite schema (source of truth for the UI)
-- Structurally mirrors supabase_schema.sql for every syncable table, plus a
-- handful of local-only tables/columns the server never sees. See SCHEMA.md.
--
-- Conventions:
--   * timestamps are stored as INTEGER (Unix millis, UTC) — cheap to compare
--     for sync logic, no string-parsing needed.
--   * booleans are stored as INTEGER (0/1) — SQLite has no native boolean.
--   * ids are TEXT (UUID), generated client-side, same value as the eventual
--     server row so no ID-translation step is needed after sync.

-- ============================================================
-- Local-only: member profile & sync bookkeeping
-- ============================================================

create table member_profile (
  id integer primary key check (id = 1), -- single row

  -- Supabase Auth identity. Populated on sign up/in; the app requires a
  -- signed-in session, but this row (and the rest of the local database)
  -- keeps working with no network once it's been written once.
  auth_user_id text,
  email text,
  phone text,

  full_name text not null,
  group_number text not null,
  role text,
  avatar_path text,        -- local file cache, for offline display
  avatar_remote_url text,  -- Supabase Storage URL, once uploaded/pulled

  created_at integer not null
);

create table sync_meta (
  key text primary key,
  value text
);
-- e.g. ('last_pulled_at', '1735689600000')

-- Optional manual-review queue (Section 2.5 "optional" conflict flagging).
-- Populated instead of overwriting when a push detects the server row
-- changed since this device last pulled it. Empty table = feature unused.
create table conflict_log (
  id text primary key default (lower(hex(randomblob(16)))),
  target_table text not null,     -- 'houses' | 'household_members' | 'visits'
  row_id text not null,
  local_snapshot text not null,   -- JSON of the local (losing) version
  server_snapshot text not null,  -- JSON of the server (winning) version
  detected_at integer not null,
  resolved integer not null default 0
);

-- ============================================================
-- Admin-configurable lists (pulled from server, read-mostly on device)
-- ============================================================

create table statuses (
  id text primary key,
  name text not null,
  color text not null,
  sort_order integer not null default 0,
  is_active integer not null default 1,

  server_updated_at integer -- last-known server state, for pull diffing
);

create table labels (
  id text primary key,
  name text not null,
  color text,
  is_active integer not null default 1,

  server_updated_at integer
);

-- ============================================================
-- Core data
-- ============================================================

create table houses (
  id text primary key,
  latitude real not null,
  longitude real not null,
  name text,
  status_id text not null references statuses(id),
  description text,

  created_by_name text not null,
  created_by_group text not null,
  created_at integer not null,
  updated_by_name text not null,
  updated_by_group text not null,
  updated_at integer not null,

  is_deleted integer not null default 0,

  -- local-only sync bookkeeping
  dirty integer not null default 1,        -- 1 until first successful push
  sync_status text not null default 'pending', -- 'synced' | 'pending' | 'conflict'
  server_updated_at integer                -- updated_at as of last successful pull, for conflict detection
);

create index houses_status_id_idx on houses (status_id);
create index houses_sync_status_idx on houses (sync_status);

create table house_labels (
  house_id text not null references houses(id) on delete cascade,
  label_id text not null references labels(id),
  primary key (house_id, label_id)
);

create table household_members (
  id text primary key,
  house_id text not null references houses(id) on delete cascade,
  full_name text not null,

  created_by_name text not null,
  created_by_group text not null,
  created_at integer not null,
  updated_by_name text not null,
  updated_by_group text not null,
  updated_at integer not null,

  is_deleted integer not null default 0,

  dirty integer not null default 1,
  sync_status text not null default 'pending',
  server_updated_at integer
);

create index household_members_house_id_idx on household_members (house_id);
create index household_members_sync_status_idx on household_members (sync_status);

create table visits (
  id text primary key,
  house_id text not null references houses(id) on delete cascade,
  household_member_id text references household_members(id) on delete cascade, -- null = general house visit
  visit_date integer not null,
  visited_by_name text not null,
  visited_by_group text not null,
  notes text,

  created_at integer not null, -- append-only: no updated_at/updated_by

  is_deleted integer not null default 0,

  dirty integer not null default 1,
  sync_status text not null default 'pending',
  server_updated_at integer
);

create index visits_house_id_idx on visits (house_id);
create index visits_household_member_id_idx on visits (household_member_id);
create index visits_sync_status_idx on visits (sync_status);
