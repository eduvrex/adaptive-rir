-- AdaptiveRIR — Supabase schema (client-agnostic)
-- Run this once in the Supabase SQL editor (or `supabase db push`).
--
-- Domain objects travel as jsonb payloads in `data`; top-level columns exist
-- for querying and sync ordering. RLS restricts every row to its owner, so
-- adding more users later needs no schema change.

create table if not exists public.plans (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    name text not null default '',
    style text not null default 'strength_rir',
    is_active boolean not null default false,
    data jsonb not null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    deleted_at timestamptz
);

create table if not exists public.workout_logs (
    id uuid primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    plan_id uuid,
    started_at timestamptz not null,
    data jsonb not null,
    updated_at timestamptz not null default now(),
    deleted_at timestamptz
);

create table if not exists public.custom_exercises (
    id text primary key,
    user_id uuid not null references auth.users (id) on delete cascade,
    data jsonb not null,
    updated_at timestamptz not null default now(),
    deleted_at timestamptz
);

create index if not exists workout_logs_user_started on public.workout_logs (user_id, started_at desc);
create index if not exists workout_logs_updated on public.workout_logs (user_id, updated_at);
create index if not exists plans_updated on public.plans (user_id, updated_at);

alter table public.plans enable row level security;
alter table public.workout_logs enable row level security;
alter table public.custom_exercises enable row level security;

create policy "own plans" on public.plans
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "own logs" on public.workout_logs
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

create policy "own custom exercises" on public.custom_exercises
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
