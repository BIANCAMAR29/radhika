-- Leaderboard for the India games (Delhi: Udd, Jalebi! · Mumbai next). Run once in Supabase: SQL Editor > New query > paste > Run.
-- Separate tables from the Guayaba leaderboard, so the two games never mix.

create table if not exists public.jalebi_scores (
  player     uuid        not null,
  game       text        not null default 'delhi' check (game in ('delhi','mumbai')),
  mode       text        not null check (mode in ('easy','medium','hard','smog','monsoon')),
  name       text        not null check (char_length(name) between 1 and 16),
  best       int         not null check (best between 1 and 5000),
  updated_at timestamptz not null default now(),
  primary key (player, game, mode)
);

create table if not exists public.jalebi_weekly (
  player     uuid        not null,
  game       text        not null default 'delhi' check (game in ('delhi','mumbai')),
  mode       text        not null check (mode in ('easy','medium','hard','smog','monsoon')),
  week       date        not null,
  name       text        not null check (char_length(name) between 1 and 16),
  best       int         not null check (best between 1 and 5000),
  updated_at timestamptz not null default now(),
  primary key (player, game, mode, week)
);

-- Anyone can read names and scores, but never the player ids.
alter table public.jalebi_scores enable row level security;
alter table public.jalebi_weekly enable row level security;
drop policy if exists "read scores" on public.jalebi_scores;
drop policy if exists "read weekly" on public.jalebi_weekly;
create policy "read scores" on public.jalebi_scores for select using (true);
create policy "read weekly" on public.jalebi_weekly for select using (true);
revoke all on public.jalebi_scores, public.jalebi_weekly from anon, authenticated;
grant select (game, mode, name, best, updated_at) on public.jalebi_scores to anon, authenticated;
grant select (game, mode, week, name, best, updated_at) on public.jalebi_weekly to anon, authenticated;

-- The only way to write: keeps each player's best, and their name up to date.
-- Weeks start Monday, India time.
create or replace function public.jalebi_submit(p_player uuid, p_name text, p_best int, p_mode text, p_game text default 'delhi')
returns void language plpgsql security definer set search_path = public as $$
declare
  n text := left(btrim(p_name), 16);
  w date := date_trunc('week', now() at time zone 'Asia/Kolkata')::date;
begin
  if p_game not in ('delhi','mumbai') or p_mode not in ('easy','medium','hard','smog','monsoon') or p_best < 1 or p_best > 5000 or n = '' then
    raise exception 'invalid score';
  end if;
  insert into jalebi_scores as s (player, game, mode, name, best) values (p_player, p_game, p_mode, n, p_best)
    on conflict (player, game, mode) do update set name = n,
      best = greatest(s.best, excluded.best),
      updated_at = case when excluded.best > s.best then now() else s.updated_at end;
  insert into jalebi_weekly as s (player, game, mode, week, name, best) values (p_player, p_game, p_mode, w, n, p_best)
    on conflict (player, game, mode, week) do update set name = n,
      best = greatest(s.best, excluded.best),
      updated_at = case when excluded.best > s.best then now() else s.updated_at end;
end $$;

revoke all on function public.jalebi_submit(uuid, text, int, text, text) from public;
grant execute on function public.jalebi_submit(uuid, text, int, text, text) to anon, authenticated;

-- Tell the API about the new tables right away, then confirm.
notify pgrst, 'reload schema';
select 'Jalebi leaderboard ready ✓' as status, count(*) as tables
from information_schema.tables where table_schema = 'public' and table_name in ('jalebi_scores','jalebi_weekly');
