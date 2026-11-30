-- Players can buy clues with the points they have earned (competitive mode).
-- Rules (agreed with the organiser, see docs/DECISIONS.md):
--   * the clue bought is the next clue, in story order, that nobody has found
--     and this player hasn't already bought;
--   * it costs the same as its points (+3 clue = 3 points);
--   * only the buyer sees it; for everyone else it stays unfound;
--   * no host approval; the host sees it in the event log and can undo it (refund).

alter table public.score_events drop constraint score_events_reason_check;
alter table public.score_events add constraint score_events_reason_check
  check (reason in ('clue', 'partial', 'solve', 'wrong_guess', 'reversal', 'purchase'));

create table public.clue_purchases (
  id             uuid primary key default gen_random_uuid(),
  round_id       uuid not null references public.rounds(id) on delete cascade,
  clue_id        uuid not null references public.clues(id) on delete cascade,
  player_id      uuid not null references public.players(id) on delete cascade,
  score_event_id uuid not null references public.score_events(id) on delete cascade,
  purchased_at   timestamptz not null default now()
);
create index clue_purchases_round on public.clue_purchases (round_id);
alter table public.clue_purchases enable row level security;
revoke all on public.clue_purchases from public, anon, authenticated;

-- A purchase counts unless its score event has been reversed (refunded).
create or replace function game_private.live_purchases(p_round_id uuid)
returns setof public.clue_purchases language sql stable as $$
  select cp.* from public.clue_purchases cp
   where cp.round_id = p_round_id
     and not exists (select 1 from public.score_events x where x.reversed_event_id = cp.score_event_id)
$$;

create or replace function game_private.auth_player(p_session public.sessions, p_token text)
returns public.players language plpgsql as $$
declare p public.players;
begin
  select * into p from public.players
   where session_id = p_session.id and status = 'active'
     and reconnect_token_hash = game_private.hash_token(coalesce(p_token, ''));
  if not found then perform game_private.fail('not_joined'); end if;
  return p;
end $$;

-- What the player can buy right now, plus the clues they already bought this round.
create or replace function game_private.player_shop(s public.sessions, p public.players)
returns jsonb language plpgsql stable as $$
declare
  r public.rounds;
  v_score int;
  v_next public.clues;
  v_reason text;
begin
  select * into r from public.rounds where id = s.current_round_id;
  select coalesce(sum(amount), 0)::int into v_score from public.score_events where player_id = p.id;

  if r.id is not null then
    select c.* into v_next from public.clues c
     where c.mystery_id = r.mystery_id
       and not exists (select 1 from public.clue_awards a
                        where a.round_id = r.id and a.clue_id = c.id and a.revoked_at is null)
       and not exists (select 1 from game_private.live_purchases(r.id) lp
                        where lp.clue_id = c.id and lp.player_id = p.id)
     order by c.sort_order limit 1;
  end if;

  v_reason := case
    when s.mode <> 'competitive' then 'cooperative'
    when p.role <> 'player' then 'spectator'
    when s.status <> 'active' or r.id is null or r.status <> 'active' then 'no_mystery'
    when r.solved_at is not null or r.revealed_at is not null then 'solved'
    when v_next.id is null then 'none_left'
    when v_score < v_next.points then 'not_enough_points'
    else null end;

  return jsonb_build_object(
    'score', v_score,
    'next_cost', v_next.points,
    'can_buy', v_reason is null,
    'blocked_reason', v_reason,
    'bought', coalesce((
       select jsonb_agg(jsonb_build_object('id', c.id, 'text', c.text, 'points', c.points,
                                           'bought_at', lp.purchased_at) order by c.sort_order)
         from game_private.live_purchases(r.id) lp
         join public.clues c on c.id = lp.clue_id
        where lp.player_id = p.id), '[]'::jsonb));
end $$;

create or replace function public.player_get_shop(p_code text, p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions;
  p public.players;
begin
  select * into s from public.sessions where public_code = upper(trim(coalesce(p_code, '')));
  if not found then perform game_private.fail('not_found'); end if;
  p := game_private.auth_player(s, p_token);
  return game_private.player_shop(s, p);
end $$;

create or replace function public.player_buy_clue(p_code text, p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions;
  p public.players;
  r public.rounds;
  shop jsonb;
  c public.clues;
  v_event uuid;
begin
  select * into s from public.sessions where public_code = upper(trim(coalesce(p_code, ''))) for update;
  if not found then perform game_private.fail('not_found'); end if;
  s := game_private.apply_expiry(s);
  p := game_private.auth_player(s, p_token);
  -- serialise purchases per player so two quick taps can't overspend
  perform 1 from public.players where id = p.id for update;

  shop := game_private.player_shop(s, p);
  if not (shop ->> 'can_buy')::boolean then
    perform game_private.fail(case shop ->> 'blocked_reason'
      when 'not_enough_points' then 'not_enough_points'
      when 'none_left' then 'no_clues_left'
      when 'cooperative' then 'buying_competitive_only'
      when 'spectator' then 'spectators_cannot_buy'
      when 'solved' then 'mystery_already_solved'
      else 'no_active_mystery' end);
  end if;

  select * into r from public.rounds where id = s.current_round_id;
  select cc.* into c from public.clues cc
   where cc.mystery_id = r.mystery_id
     and not exists (select 1 from public.clue_awards a
                      where a.round_id = r.id and a.clue_id = cc.id and a.revoked_at is null)
     and not exists (select 1 from game_private.live_purchases(r.id) lp
                      where lp.clue_id = cc.id and lp.player_id = p.id)
   order by cc.sort_order limit 1;

  insert into public.score_events (session_id, round_id, player_id, amount, reason, clue_id)
  values (s.id, r.id, p.id, -c.points, 'purchase', c.id)
  returning id into v_event;
  insert into public.clue_purchases (round_id, clue_id, player_id, score_event_id)
  values (r.id, c.id, p.id, v_event);

  perform game_private.touch(s.id);
  return game_private.player_shop(s, p);
end $$;

-- Host view: which players bought each clue.
create or replace function public.host_get_state(p_code text, p_credential text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions := game_private.auth_host(p_code, p_credential, true);
  r public.rounds;
begin
  if s.current_round_id is not null then
    select * into r from public.rounds where id = s.current_round_id;
  end if;
  return jsonb_build_object(
    'session', game_private.session_json(s),
    'board', game_private.scoreboard(s),
    'round', case when r.id is null then null else
      game_private.public_round(r.id) || jsonb_build_object(
        'solution', m.private_solution,
        'revealed', r.revealed_at is not null,
        'clues', (select jsonb_agg(jsonb_build_object(
                     'id', c.id, 'text', c.text, 'points', c.points, 'sort_order', c.sort_order,
                     'award', (select jsonb_build_object('id', a.id, 'player_id', a.player_id,
                                       'player', p.display_name, 'awarded_at', a.awarded_at)
                                 from public.clue_awards a
                                 left join public.players p on p.id = a.player_id
                                where a.round_id = r.id and a.clue_id = c.id and a.revoked_at is null),
                     'bought_by', coalesce((select jsonb_agg(bp.display_name order by lp.purchased_at)
                                    from game_private.live_purchases(r.id) lp
                                    join public.players bp on bp.id = lp.player_id
                                   where lp.clue_id = c.id), '[]'::jsonb))
                   order by c.sort_order)
                  from public.clues c where c.mystery_id = r.mystery_id))
      end,
    'catalog', (select jsonb_agg(jsonb_build_object(
                  'id', mm.id, 'title', mm.title, 'category', mm.category, 'difficulty', mm.difficulty,
                  'played', exists (select 1 from public.rounds rr where rr.session_id = s.id and rr.mystery_id = mm.id))
                order by mm.id)
                from public.mysteries mm where mm.active),
    'link_requests', coalesce((
       select jsonb_agg(jsonb_build_object('id', lr.id, 'player_id', lr.player_id,
                'player', p.display_name, 'created_at', lr.created_at) order by lr.created_at)
         from public.link_requests lr join public.players p on p.id = lr.player_id
        where lr.session_id = s.id and lr.status = 'pending' and p.status = 'active'), '[]'::jsonb),
    'events', coalesce((
       select jsonb_agg(ev order by (ev ->> 'created_at') desc) from (
         select jsonb_build_object(
                  'id', e.id, 'reason', e.reason, 'amount', e.amount,
                  'player', p.display_name, 'round_seq', rr.seq,
                  'clue', c.text, 'created_at', e.created_at,
                  'reversed', exists (select 1 from public.score_events x where x.reversed_event_id = e.id),
                  'reverses', e.reversed_event_id) as ev
           from public.score_events e
           left join public.players p on p.id = e.player_id
           left join public.rounds rr on rr.id = e.round_id
           left join public.clues c on c.id = e.clue_id
          where e.session_id = s.id
          order by e.created_at desc limit 60) q), '[]'::jsonb))
  from (select 1) dummy
  left join public.mysteries m on m.id = r.mystery_id;
end $$;

-- Undo now also covers purchases (refunds the points; the clue becomes buyable again).
create or replace function public.host_reverse_event(p_code text, p_credential text, p_event_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions := game_private.auth_host(p_code, p_credential);
  e public.score_events;
begin
  select * into e from public.score_events where id = p_event_id and session_id = s.id;
  if not found or e.reason not in ('partial', 'solve', 'wrong_guess', 'purchase') then
    perform game_private.fail('invalid_event');
  end if;
  if exists (select 1 from public.score_events where reversed_event_id = e.id) then
    perform game_private.fail('already_reversed');
  end if;
  insert into public.score_events (session_id, round_id, player_id, amount, reason, clue_id, reversed_event_id)
  values (s.id, e.round_id, e.player_id, -e.amount, 'reversal', e.clue_id, e.id);
  if e.reason = 'solve' then
    update public.rounds set solved_at = null, solved_by = null where id = e.round_id;
  end if;
  perform game_private.touch(s.id);
end $$;

revoke all on function game_private.live_purchases(uuid), game_private.auth_player(public.sessions, text),
  game_private.player_shop(public.sessions, public.players) from public, anon, authenticated;
revoke all on function public.player_get_shop(text, text), public.player_buy_clue(text, text) from public;
grant execute on function public.player_get_shop(text, text), public.player_buy_clue(text, text) to anon, authenticated;
