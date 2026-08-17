# Database Schema Design

Two schemas, kept structurally parallel so the sync engine can map rows 1:1:

- `supabase_schema.sql` — the Postgres backend (source of truth once synced)
- `local_schema.sql` — the on-device SQLite schema (source of truth for the UI at all times)

## Design decisions

**IDs are client-generated UUIDs (text), not server auto-increment.**
A house created offline needs a permanent ID the moment it's created, before any server round trip — auto-increment IDs can't do that without a temp-ID swap step. UUIDs generated on-device avoid that whole class of bug.

**Default status ids are fixed literals, identical in both schemas.**
Every device seeds the default status list locally on first launch (`AppDatabase._seedDefaultStatuses()`) so it's usable before ever reaching the network — but if that seed used random ids independently on-device and on Supabase, the two "Not Visited" rows would end up with different ids. A pushed house's `status_id` would then fail Supabase's foreign key (no row with that id exists there), and pulling statuses would create duplicate rows locally instead of updating the seed. Fixed ids (`11111111-1111-1111-1111-111111111101` etc.) sidestep this entirely: local and server seeds are, by construction, "the same rows."

**Statuses and labels are normalized tables, not enums/arrays.**
Section 2.7 requires admin-configurable status/label lists without a code change. `statuses` and `labels` are rows, editable from the (future) admin screen. `house_labels` is the join table for the many-to-many. An `is_active` flag lets admins retire a status/label without breaking historical houses that reference it (hard-deleting would orphan references or require a cascade the field workers don't expect).

**Visits are append-only — no `updated_at`/`updated_by`.**
Per spec (2.3), visit history builds up rather than overwriting. Giving visits mutable fields would invite "quick edits" that defeat the audit trail. If a visit is logged in error, the plan is to soft-delete (`is_deleted`) rather than edit — keeps the log honest.

**`house_id` is always set on `visits`, even for member-specific visits.**
This is what makes the "combined view at the house level" (2.3) a single query instead of a join through `household_members`.

**Attribution is denormalized onto every row (`created_by_name`, `created_by_group`, etc.) rather than a foreign key to a `members` table.**
There is no login and no server-side member registry (2.6) — the "member" is just whatever a phone's local profile says at write time. Denormalizing avoids inventing a members table that would need its own sync/merge logic for something that's really just a label on a record.

**Sync bookkeeping lives only in the local schema, never in Postgres.**
`dirty`, `sync_status`, and `sync_meta` are concepts the server doesn't need to know about — from Supabase's point of view every row is just "current state." Keeping them local-only means the Postgres schema stays a plain data model, not a sync protocol.

## Conflict detection

Each syncable row carries `updated_at` (server-authoritative) and, locally, `server_updated_at` — the value that was current as of the last successful pull for that row. On push:

1. If local `dirty = 1` and local `server_updated_at` still matches what's currently on the server → safe last-write-wins push.
2. If local `dirty = 1` but the server's current `updated_at` is newer than the local `server_updated_at` → someone else edited it since this device last saw it. Default behavior (per plan 2.5) is still last-write-wins, but this is the exact branch where a future "flag for manual review" feature would hook in — write the conflicting local version to `conflict_log` instead of overwriting, and let an admin screen resolve it.

`sync_meta` stores a single `last_pulled_at` timestamp (per table, if pull performance ever requires splitting it) so pulls can be incremental (`WHERE updated_at > :last_pulled_at`) instead of full-table scans.

## Soft deletes everywhere

`is_deleted` instead of `DELETE` on every syncable table. A hard delete on one device has no way to propagate to a device that's still offline — there'd be nothing left to tell it "this row is gone." A soft-delete flag syncs like any other field update.

## Sync status enum (local only)

`sync_status`: `'synced'` | `'pending'` | `'conflict'` — drives the per-marker indicator in 2.4. Derived from `dirty` + `conflict_log` presence rather than hand-maintained, but stored as a column for cheap map-marker queries.

## Authentication & profiles

The app now requires a signed-in Supabase Auth account (email + password), but stays offline-first: `supabase_flutter` persists the session on-device, so after the first successful sign-in every later launch restores it locally with no network call, and `member_profile` (extended with `auth_user_id`, `email`, `phone`, `role`, `avatar_path`, `avatar_remote_url`) keeps working exactly like the rest of the local schema — read/write with no network required.

**`profiles` is a separate table from `houses`/`visits` attribution, not a replacement for it.** Houses and visits still denormalize `created_by_name`/`created_by_group` onto every row (see below) — `profiles` just supplies those values from the signed-in account instead of a one-time local form. Keeping the two decoupled meant adding auth touched none of the existing sync/conflict logic.

**The `profiles` row is created by a Postgres trigger (`handle_new_user`), not a client-side insert.** If the Supabase project has "Confirm email" on, `auth.signUp()` returns before a session exists — a client insert into `profiles` right after would be rejected by RLS (no `auth.uid()` yet). A trigger on `auth.users` runs server-side regardless of confirmation state, so the profile row always exists once the account does.

**Avatar upload is best-effort, piggybacked on the existing manual sync.** The picked image is cached locally (`avatar_path`) immediately, so it displays offline right away. Upload to the `avatars` storage bucket (and writing the resulting URL to `avatar_remote_url` / `profiles.avatar_url`) happens the next time `SyncService.sync()` runs — same "local is truth, server sync is opportunistic" model as houses.

## Security note (flagging, not blocking)

`houses`/`labels`/`statuses`/`house_labels`/`household_members`/`visits` still use permissive `anon`-role policies (equivalent to no RLS) — adding auth didn't change who can read/write ministry data, only who can own a `profiles` row and avatar. That was a deliberate scope decision, not an oversight: locking those tables to `authenticated` + per-row ownership is a bigger change (it would mean every device sync call needs a live session, and raises questions about shared/team access) worth doing as its own piece of work. Worth revisiting if the group grows past "everyone is trusted."
