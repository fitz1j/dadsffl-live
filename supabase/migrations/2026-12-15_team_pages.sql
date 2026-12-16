-- DadsFFL — team pages: all weeks up front, login-only lineup checks, kickoff locks (2026-12-15)
--
-- Run once in the Supabase dashboard: SQL Editor -> New query -> paste -> Run.
-- Safe to re-run. Needs 2026-11-25_waivers.sql (league_members, my_team()).
--
-- RUN THIS AT THE SAME TIME AS THE PAGE CHANGE GOES LIVE: after it runs, the old
-- weekly.html checkboxes can no longer save (anonymous writes are removed), and
-- the new team.html saves only through set_lineup_pick() below.

-- 1. Every 2026 week exists from the start -----------------------------------
-- Regular season = ESPN season type 2. Weeks 16-17 are the DADS playoffs.
-- fetch-and-score upserts on label, so it reuses these rows when games start.
insert into public.weeks (season_id, season_type, week_number, label, title)
select s.id, 2, w, 'reg-wk' || lpad(w::text, 2, '0'), 'Week ' || w
from public.seasons s, generate_series(1, 17) as w
where s.year = 2026
on conflict (label) do nothing;

-- 2. Site admin (can edit any team, and past a kickoff lock) ----------------
alter table public.league_members add column if not exists is_admin boolean not null default false;
update public.league_members set is_admin = true where email = 'fitz1j@gmail.com';

create or replace function public.is_admin() returns boolean
  language sql stable security definer set search_path = public as $$
  select coalesce((select is_admin from public.league_members
                   where email = lower(auth.jwt() ->> 'email')), false)
$$;
grant execute on function public.is_admin() to authenticated;

-- 3. Lineup checks: no more anonymous writes --------------------------------
-- Everyone can still READ every team's checks (scoreboard, lineup report task).
drop policy if exists "lineup_picks check"   on public.lineup_picks;
drop policy if exists "lineup_picks uncheck" on public.lineup_picks;
revoke insert, delete, update on public.lineup_picks from anon, authenticated;

-- 4. The only write path ----------------------------------------------------
-- p_nfl is the player's NFL team as ESPN spells it (WSH, not WAS); the page
-- sends it from the roster. A player is locked once ESPN has his team's game
-- for that week as live ('in') or final ('post'). Bye/free-agent players have no
-- game, so the page itself disables them.
create or replace function public.set_lineup_pick(
  p_week_id bigint, p_team text, p_player text, p_nfl text, p_on boolean
) returns text
  language plpgsql security definer set search_path = public as $$
declare
  v_admin boolean := public.is_admin();
  v_mine  text    := public.my_team();
begin
  if auth.uid() is null then
    raise exception 'Sign in to change a lineup.';
  end if;
  if not v_admin and (v_mine is null or v_mine <> p_team) then
    raise exception 'You can only change your own team''s lineup.';
  end if;
  if not v_admin and exists (
    select 1 from public.games g
    where g.week_id = p_week_id
      and g.state in ('in', 'post')
      and upper(coalesce(p_nfl, '')) in (upper(g.home_abbrev), upper(g.away_abbrev))
  ) then
    raise exception '% is locked: his game has started.', p_player;
  end if;

  if p_on then
    insert into public.lineup_picks (week_id, team, player)
    values (p_week_id, p_team, p_player)
    on conflict do nothing;
    return 'checked';
  else
    delete from public.lineup_picks
    where week_id = p_week_id and team = p_team and player = p_player;
    return 'unchecked';
  end if;
end $$;
revoke all on function public.set_lineup_pick(bigint, text, text, text, boolean) from public, anon;
grant execute on function public.set_lineup_pick(bigint, text, text, text, boolean) to authenticated;

-- Sanity checks: 17 rows, and your own row should show is_admin = true.
select week_number, label from public.weeks w join public.seasons s on s.id = w.season_id
 where s.year = 2026 and w.season_type = 2 order by week_number;
select email, team, is_commissioner, is_admin from public.league_members order by team;
