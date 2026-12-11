-- Trivia Battle: make looking answers up not worth it (11 Dec 2026).
--   * the host chooses the time per question (8 to 30 s; the app offers 8, 12 and 20, default 12);
--   * points fall from 10 at the start to 2 at the buzzer (was 10 to 5).

create or replace function game_private.trivia_points(r public.trivia_rounds, p_at timestamptz)
returns int language sql immutable as $$
  select greatest(2, least(10, 2 + round(8 * extract(epoch from (r.closes_at - p_at))
                                          / greatest(1, extract(epoch from (r.closes_at - r.opened_at))))::int))
$$;

drop function public.host_trivia_next(text, text, text);
create or replace function public.host_trivia_next(p_code text, p_credential text, p_category text default null,
                                                   p_seconds int default 12)
returns void language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions := game_private.auth_host(p_code, p_credential);
  v_q uuid;
  v_round uuid;
begin
  if s.game <> 'trivia_battle' then perform game_private.fail('wrong_game'); end if;
  if p_seconds is null or p_seconds not between 8 and 30 then perform game_private.fail('invalid_seconds'); end if;
  if exists (select 1 from public.trivia_rounds where session_id = s.id and status = 'open') then
    perform game_private.fail('question_open');
  end if;
  select q.id into v_q from public.trivia_questions q
   where q.active
     and (p_category is null or q.category = p_category)
     and not exists (select 1 from public.trivia_rounds r where r.session_id = s.id and r.question_id = q.id)
   order by random() limit 1;
  if v_q is null then perform game_private.fail('no_questions_left'); end if;

  insert into public.trivia_rounds (session_id, question_id, seq, closes_at)
  values (s.id, v_q,
          coalesce((select max(seq) from public.trivia_rounds where session_id = s.id), 0) + 1,
          now() + make_interval(secs => p_seconds))
  returning id into v_round;

  update public.sessions set
     current_trivia_id = v_round,
     status = 'active',
     started_at = coalesce(started_at, now()),
     expires_at = coalesce(expires_at, now() + make_interval(mins => (settings ->> 'duration_minutes')::int))
   where id = s.id;
  perform game_private.touch(s.id);
end $$;

revoke all on function game_private.trivia_points(public.trivia_rounds, timestamptz) from public, anon, authenticated;
revoke all on function public.host_trivia_next(text, text, text, int) from public;
grant execute on function public.host_trivia_next(text, text, text, int) to anon, authenticated;
