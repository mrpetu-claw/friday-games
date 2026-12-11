-- Switch game mid-session (11 Dec 2026): the host changes Mystery Stories <-> Trivia Battle
-- without a new code. Kept: code, players, mode, the running 60-minute clock.
-- Reset: everyone's points (score history, clue awards and purchases), the current
-- mystery or question. Counts on the results ("N mysteries solved", "N questions
-- played") only count the current game.

alter table public.sessions
  add column game_round_seq  int not null default 0,   -- mysteries before the current game
  add column game_trivia_seq int not null default 0;   -- questions before the current game

create or replace function public.host_switch_game(p_code text, p_credential text, p_game text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions := game_private.auth_host(p_code, p_credential);
begin
  if p_game not in ('mystery_stories', 'trivia_battle') then perform game_private.fail('invalid_game'); end if;
  if p_game = s.game then perform game_private.fail('same_game'); end if;

  update public.rounds set status = 'closed', ended_at = now()
   where session_id = s.id and status = 'active';
  update public.trivia_rounds set status = 'revealed', revealed_at = now()
   where session_id = s.id and status = 'open';
  -- points start again from zero (clue awards and purchases go with their events)
  delete from public.score_events where session_id = s.id;

  update public.sessions set
     game = p_game,
     game_round_seq = coalesce((select max(seq) from public.rounds where session_id = s.id), 0),
     game_trivia_seq = coalesce((select max(seq) from public.trivia_rounds where session_id = s.id), 0),
     current_round_id = null,
     current_trivia_id = null
   where id = s.id;
  perform game_private.touch(s.id);
end $$;

-- Scoreboard: played/solved counts cover the current game only.
create or replace function game_private.scoreboard(p_session public.sessions)
returns jsonb language sql stable as $$
  with totals as (
    select p.id, p.display_name, p.role, p.join_method,
           (p.reconnect_token_hash is not null) as connected_identity,
           coalesce(sum(e.amount), 0)::int as score,
           count(*) filter (where e.reason = 'clue')::int
             - count(*) filter (where e.reason = 'reversal' and r.reason = 'clue')::int as clues,
           count(*) filter (where e.reason = 'trivia')::int as correct
      from public.players p
      left join public.score_events e on e.player_id = p.id
      left join public.score_events r on r.id = e.reversed_event_id
     where p.session_id = p_session.id and p.status = 'active'
     group by p.id
  ), top as (
    select max(score) as best from totals where role = 'player'
  )
  select jsonb_build_object(
    'players', coalesce((
       select jsonb_agg(jsonb_build_object(
                'id', t.id, 'name', t.display_name, 'role', t.role,
                'join_method', t.join_method, 'linked', t.connected_identity,
                'score', t.score, 'clues', t.clues, 'correct', t.correct)
              order by t.role, t.score desc, lower(t.display_name))
         from totals t), '[]'::jsonb),
    'team_score', (select coalesce(sum(amount), 0)::int from public.score_events where session_id = p_session.id),
    'mysteries_played', (select count(*) from public.rounds
                          where session_id = p_session.id and seq > p_session.game_round_seq),
    'mysteries_solved', (select count(*) from public.rounds
                          where session_id = p_session.id and solved_at is not null and seq > p_session.game_round_seq),
    'questions_played', (select count(*) from public.trivia_rounds
                          where session_id = p_session.id and seq > p_session.game_trivia_seq),
    'winners', case
       when p_session.status = 'ended' and p_session.mode = 'competitive' then coalesce((
         select jsonb_agg(t.display_name order by lower(t.display_name))
           from totals t, top
          where t.role = 'player' and t.score = top.best and top.best > 0), '[]'::jsonb)
       else null end,
    'team_success', case
       when p_session.mode = 'cooperative' then
         (select coalesce(sum(amount), 0) from public.score_events where session_id = p_session.id)
           >= (p_session.settings ->> 'coop_target')::int
       else null end
  )
$$;

revoke all on function game_private.scoreboard(public.sessions) from public, anon, authenticated;
revoke all on function public.host_switch_game(text, text, text) from public;
grant execute on function public.host_switch_game(text, text, text) to anon, authenticated;
