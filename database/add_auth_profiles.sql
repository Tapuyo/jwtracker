-- Adds auth/profile support (Supabase Auth email+password accounts) on top
-- of the existing schema. Safe to run once against a database that already
-- has statuses/houses/etc. — this file only adds the new `profiles` table,
-- its trigger/policies, and the avatars storage bucket. See SCHEMA.md
-- "Authentication & profiles" for the design rationale.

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
