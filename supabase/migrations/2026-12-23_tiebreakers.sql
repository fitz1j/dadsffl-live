-- DadsFFL — playoff tiebreakers (Rule VII-D) (2026-12-23)
--
-- Run once in the Supabase dashboard: SQL Editor -> New query -> paste -> Run.
-- Safe to re-run. Needs 2026-12-15_team_pages.sql (is_admin(), my_team()).
-- Until it runs, the pages say tiebreakers aren't available; nothing else changes.

-- 1. Up to three players per team per playoff week, in order ------------------
create table if not exists public.tiebreakers (
  week_id    bigint   not null references public.weeks(id) on delete cascade,
  team       text     not null check (team in ('PD','OS','FAB','WILD','SV','RHR','COM','NUTS')),
  rank       smallint not null check (rank between 1 and 3),
  player     text     not null,
  updated_at timestamptz not null default now(),
  updated_by text,
  primary key (week_id, team, rank),
  unique (week_id, team, player)
);

-- Everyone can read them (like lineups); nobody writes to the table directly.
alter table public.tiebreakers enable row level security;
drop policy if exists "tiebreakers read" on public.tiebreakers;
create policy "tiebreakers read" on public.tiebreakers for select to anon, authenticated using (true);
revoke all on public.tiebreakers from anon, authenticated;
grant select (week_id, team, rank, player, updated_at) on public.tiebreakers to anon, authenticated;

-- 2. The only write path ------------------------------------------------------
-- p_players is the whole list in order, e.g. array['Josh Allen', null, 'CeeDee Lamb'].
-- Locked once ANY game of the week has started (not just the player's own game).
create or replace function public.set_tiebreakers(p_week_id bigint, p_team text, p_players text[])
returns text
  language plpgsql security definer set search_path = public as $$
declare
  v_admin boolean := public.is_admin();
  v_mine  text    := public.my_team();
  v_named text[];
begin
  if auth.uid() is null then
    raise exception 'Sign in to set tiebreakers.';
  end if;
  if not v_admin and (v_mine is null or v_mine <> p_team) then
    raise exception 'You can only set your own team''s tiebreakers.';
  end if;
  if not exists (select 1 from public.weeks
                 where id = p_week_id and season_type = 2 and week_number in (16, 17)) then
    raise exception 'Tiebreakers are only used in weeks 16 and 17.';
  end if;
  if not v_admin and exists (select 1 from public.games
                             where week_id = p_week_id and state in ('in', 'post')) then
    raise exception 'Tiebreakers are locked: the first game of the week has started.';
  end if;
  if coalesce(cardinality(p_players), 0) > 3 then
    raise exception 'Only three tiebreakers are allowed.';
  end if;
  select coalesce(array_agg(x), '{}') into v_named
    from unnest(p_players) as x where nullif(trim(x), '') is not null;
  if (select count(distinct x) from unnest(v_named) as x) <> cardinality(v_named) then
    raise exception 'Each tiebreaker must be a different player.';
  end if;

  delete from public.tiebreakers where week_id = p_week_id and team = p_team;
  insert into public.tiebreakers (week_id, team, rank, player, updated_by)
  select p_week_id, p_team, u.r, u.x, lower(auth.jwt() ->> 'email')
    from unnest(p_players) with ordinality as u(x, r)
   where nullif(trim(u.x), '') is not null;
  return 'saved';
end $$;
revoke all on function public.set_tiebreakers(bigint, text, text[]) from public, anon;
grant execute on function public.set_tiebreakers(bigint, text, text[]) to authenticated;

-- Sanity check: should run without an error and show 0 rows the first time.
select week_id, team, rank, player, updated_at from public.tiebreakers order by 1, 2, 3;
