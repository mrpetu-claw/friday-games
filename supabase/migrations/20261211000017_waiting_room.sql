-- Waiting room (11 Dec 2026): a neutral "game" that holds everyone while the host
-- decides what to play. A game can be created as a waiting room, and the host can
-- switch to and from it like any other game. The clock only starts with the first
-- mystery or question, so time in the waiting room before that doesn't count.

create or replace function public.create_session(p_mode text, p_coop_target int default 60,
                                                 p_game text default 'mystery_stories')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_code text;
  v_cred text := game_private.new_token();
  v_id uuid;
begin
  if p_mode not in ('competitive', 'cooperative') then perform game_private.fail('invalid_mode'); end if;
  if p_game not in ('mystery_stories', 'trivia_battle', 'waiting_room') then perform game_private.fail('invalid_game'); end if;
  if p_coop_target is null or p_coop_target < 5 or p_coop_target > 1000 then
    perform game_private.fail('invalid_target');
  end if;
  if game_private.is_limited('create', 20, interval '1 hour') then perform game_private.fail('rate_limited'); end if;
  perform game_private.record_hit('create', interval '1 hour');

  loop
    v_code := game_private.new_public_code();
    exit when not exists (select 1 from public.sessions where public_code = v_code);
  end loop;

  insert into public.sessions (public_code, game, mode, settings)
  values (v_code, p_game, p_mode, jsonb_build_object(
     'partial', 5, 'solve', 15, 'wrong_guess', -2,
     'question_seconds', 20,
     'coop_target', p_coop_target, 'duration_minutes', 60))
  returning id into v_id;

  insert into public.host_credentials (session_id, credential_hash)
  values (v_id, game_private.hash_token(v_cred));

  return jsonb_build_object('code', v_code, 'host_credential', v_cred);
end $$;

create or replace function public.host_switch_game(p_code text, p_credential text, p_game text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions := game_private.auth_host(p_code, p_credential);
begin
  if p_game not in ('mystery_stories', 'trivia_battle', 'waiting_room') then perform game_private.fail('invalid_game'); end if;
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
