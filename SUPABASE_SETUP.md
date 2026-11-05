# Cloud backup setup (optional)

The app is fully usable offline. Cloud backup is an optional account that syncs
plans and workouts between a user's devices through a Supabase project you own.
Leave it unconfigured and the account section never appears in Settings.

## 1. Create the project

<https://supabase.com/dashboard> → **New project**. Any region.

## 2. Create the tables and the account-deletion function

In **SQL Editor**, run `supabase/migrations/001_init.sql`, then
`supabase/migrations/002_account_deletion.sql`.

## 3. Email sign-in

**Authentication → Providers → Email** is on by default. Keep **Confirm email**
on for a public release.

## 4. Configure the build

In `AdaptiveRIR/AdaptiveRIR/Info.plist` set:

- `SupabaseURL` → dashboard → Settings → API → *Project URL*
- `SupabaseAnonKey` → same page, the `anon` `public` key

The anon key is safe to ship: every table has row-level security, so a user can
only ever read and write their own rows.

Sync is manual (Settings → Sync now) plus automatic after sign-in. Last write
wins per record.
