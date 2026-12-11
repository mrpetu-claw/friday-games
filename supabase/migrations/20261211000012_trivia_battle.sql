-- Trivia Battle: the second game. Shares the session engine (codes, players,
-- 60-minute timer, scoreboard, realtime) with Mystery Stories.
-- Rules (agreed 11 Dec 2026, see docs/DECISIONS.md):
--   * the host opens one multiple-choice question at a time (4 options, 20 s);
--   * players answer on their own device, once per question;
--   * a correct answer earns 10 points at the start, falling to 5 at the buzzer;
--     wrong or no answer earns 0;
--   * points are added only when the host reveals the answer, so the
--     scoreboard never gives the answer away mid-question;
--   * cooperative mode adds everyone's points to the team score.

-- ---------------------------------------------------------------- content
create table public.trivia_questions (
  id         uuid primary key default gen_random_uuid(),
  category   text not null,
  difficulty text not null default 'Medium' check (difficulty in ('Easy', 'Medium', 'Hard')),
  question   text not null check (length(question) between 5 and 300),
  options    text[] not null check (array_length(options, 1) = 4),
  correct    int  not null check (correct between 0 and 3),
  active     boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index trivia_questions_unique on public.trivia_questions (lower(question));

-- ---------------------------------------------------------------- play
create table public.trivia_rounds (
  id          uuid primary key default gen_random_uuid(),
  session_id  uuid not null references public.sessions(id) on delete cascade,
  question_id uuid not null references public.trivia_questions(id) on delete cascade,
  seq         int  not null,
  status      text not null default 'open' check (status in ('open', 'revealed')),
  opened_at   timestamptz not null default now(),
  closes_at   timestamptz not null,
  revealed_at timestamptz,
  unique (session_id, seq)
);
create unique index trivia_rounds_one_open on public.trivia_rounds (session_id) where status = 'open';

create table public.trivia_answers (
  round_id    uuid not null references public.trivia_rounds(id) on delete cascade,
  player_id   uuid not null references public.players(id) on delete cascade,
  choice      int  not null check (choice between 0 and 3),
  answered_at timestamptz not null default now(),
  primary key (round_id, player_id)
);

alter table public.sessions add column current_trivia_id uuid
  references public.trivia_rounds(id) on delete set null;

alter table public.score_events add column trivia_round_id uuid
  references public.trivia_rounds(id) on delete cascade;
alter table public.score_events drop constraint score_events_reason_check;
alter table public.score_events add constraint score_events_reason_check
  check (reason in ('clue', 'partial', 'solve', 'wrong_guess', 'reversal', 'purchase', 'trivia'));

alter table public.trivia_questions enable row level security;
alter table public.trivia_rounds    enable row level security;
alter table public.trivia_answers   enable row level security;
revoke all on public.trivia_questions, public.trivia_rounds, public.trivia_answers from public, anon, authenticated;

-- ---------------------------------------------------------------- helpers
-- Points for a correct answer: 10 at the start, 5 at the buzzer.
create or replace function game_private.trivia_points(r public.trivia_rounds, p_at timestamptz)
returns int language sql immutable as $$
  select greatest(5, least(10, 5 + round(5 * extract(epoch from (r.closes_at - p_at))
                                          / greatest(1, extract(epoch from (r.closes_at - r.opened_at))))::int))
$$;

-- Public view of a question. The answer and results appear only after reveal.
create or replace function game_private.trivia_public(p_round_id uuid) returns jsonb
language sql stable as $$
  select jsonb_build_object(
    'id', r.id, 'seq', r.seq, 'status', r.status,
    'opened_at', r.opened_at, 'closes_at', r.closes_at, 'revealed_at', r.revealed_at,
    'category', q.category, 'difficulty', q.difficulty,
    'question', q.question, 'options', to_jsonb(q.options),
    'answered', (select count(*) from public.trivia_answers a where a.round_id = r.id),
    'eligible', (select count(*) from public.players p
                  where p.session_id = r.session_id and p.status = 'active' and p.role = 'player'),
    'correct', case when r.status = 'revealed' then q.correct end,
    'counts', case when r.status = 'revealed' then (
       select jsonb_agg((select count(*) from public.trivia_answers a where a.round_id = r.id and a.choice = i) order by i)
         from generate_series(0, 3) i) end,
    'fastest', case when r.status = 'revealed' then (
       select jsonb_build_object('name', p.display_name,
                'seconds', round(extract(epoch from (a.answered_at - r.opened_at))::numeric, 1))
         from public.trivia_answers a join public.players p on p.id = a.player_id
        where a.round_id = r.id and a.choice = q.correct
        order by a.answered_at limit 1) end)
  from public.trivia_rounds r join public.trivia_questions q on q.id = r.question_id
  where r.id = p_round_id
$$;

-- Scoreboard: adds the number of correct trivia answers per player.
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
    'mysteries_played', (select count(*) from public.rounds where session_id = p_session.id),
    'mysteries_solved', (select count(*) from public.rounds where session_id = p_session.id and solved_at is not null),
    'questions_played', (select count(*) from public.trivia_rounds where session_id = p_session.id),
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

-- ---------------------------------------------------------------- session
drop function public.create_session(text, int);
create or replace function public.create_session(p_mode text, p_coop_target int default 60,
                                                 p_game text default 'mystery_stories')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_code text;
  v_cred text := game_private.new_token();
  v_id uuid;
begin
  if p_mode not in ('competitive', 'cooperative') then perform game_private.fail('invalid_mode'); end if;
  if p_game not in ('mystery_stories', 'trivia_battle') then perform game_private.fail('invalid_game'); end if;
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

create or replace function public.get_public_state(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions;
begin
  if game_private.is_limited('lookup_fail', 30, interval '10 minutes') then
    perform game_private.fail('rate_limited');
  end if;
  select * into s from public.sessions where public_code = upper(trim(coalesce(p_code, '')));
  if not found then
    perform game_private.record_hit('lookup_fail', interval '10 minutes');
    return jsonb_build_object('error', 'not_found');
  end if;
  s := game_private.apply_expiry(s);
  return jsonb_build_object(
    'session', game_private.session_json(s),
    'round', case when s.current_round_id is null then null
                  else game_private.public_round(s.current_round_id) end,
    'trivia', case when s.current_trivia_id is null then null
                   else game_private.trivia_public(s.current_trivia_id) end,
    'board', game_private.scoreboard(s));
end $$;

-- ---------------------------------------------------------------- host
create or replace function public.host_trivia_next(p_code text, p_credential text, p_category text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions := game_private.auth_host(p_code, p_credential);
  v_q uuid;
  v_round uuid;
begin
  if s.game <> 'trivia_battle' then perform game_private.fail('wrong_game'); end if;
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
          now() + make_interval(secs => coalesce((s.settings ->> 'question_seconds')::int, 20)))
  returning id into v_round;

  update public.sessions set
     current_trivia_id = v_round,
     status = 'active',
     started_at = coalesce(started_at, now()),
     expires_at = coalesce(expires_at, now() + make_interval(mins => (settings ->> 'duration_minutes')::int))
   where id = s.id;
  perform game_private.touch(s.id);
end $$;

create or replace function public.host_trivia_reveal(p_code text, p_credential text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions := game_private.auth_host(p_code, p_credential);
  r public.trivia_rounds;
  q public.trivia_questions;
begin
  select * into r from public.trivia_rounds where session_id = s.id and status = 'open' for update;
  if not found then perform game_private.fail('no_open_question'); end if;
  select * into q from public.trivia_questions where id = r.question_id;

  insert into public.score_events (session_id, player_id, amount, reason, trivia_round_id)
  select s.id, a.player_id, game_private.trivia_points(r, a.answered_at), 'trivia', r.id
    from public.trivia_answers a
    join public.players p on p.id = a.player_id and p.status = 'active' and p.role = 'player'
   where a.round_id = r.id and a.choice = q.correct;

  update public.trivia_rounds set status = 'revealed', revealed_at = now() where id = r.id;
  perform game_private.touch(s.id);
end $$;

-- Host-only view of the current question: the answer and who has answered.
create or replace function public.host_trivia_state(p_code text, p_credential text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions := game_private.auth_host(p_code, p_credential, true);
begin
  return jsonb_build_object(
    'correct', (select q.correct from public.trivia_rounds r join public.trivia_questions q on q.id = r.question_id
                 where r.id = s.current_trivia_id),
    'answered', coalesce((
       select jsonb_agg(jsonb_build_object('name', p.display_name, 'choice', a.choice,
                         'seconds', round(extract(epoch from (a.answered_at - r.opened_at))::numeric, 1))
                        order by a.answered_at)
         from public.trivia_answers a
         join public.trivia_rounds r on r.id = a.round_id
         join public.players p on p.id = a.player_id
        where a.round_id = s.current_trivia_id), '[]'::jsonb),
    'categories', coalesce((
       select jsonb_agg(jsonb_build_object('name', c.category, 'left', c.n) order by c.category)
         from (select q.category, count(*) filter (
                        where not exists (select 1 from public.trivia_rounds r
                                           where r.session_id = s.id and r.question_id = q.id)) as n
                 from public.trivia_questions q where q.active group by q.category) c), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------- player
create or replace function public.player_trivia_answer(p_code text, p_token text, p_round_id uuid, p_choice int)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions;
  p public.players;
  r public.trivia_rounds;
begin
  select * into s from public.sessions where public_code = upper(trim(coalesce(p_code, '')));
  if not found then perform game_private.fail('not_found'); end if;
  s := game_private.apply_expiry(s);
  if s.status = 'ended' then perform game_private.fail('session_ended'); end if;
  p := game_private.auth_player(s, p_token);
  if p.role <> 'player' then perform game_private.fail('spectators_cannot_answer'); end if;
  if p_choice is null or p_choice not between 0 and 3 then perform game_private.fail('invalid_choice'); end if;

  select * into r from public.trivia_rounds where id = p_round_id and session_id = s.id;
  if not found or r.status <> 'open' then perform game_private.fail('question_closed'); end if;
  -- one second of grace for network delay
  if now() > r.closes_at + interval '1 second' then perform game_private.fail('too_late'); end if;

  insert into public.trivia_answers (round_id, player_id, choice) values (r.id, p.id, p_choice)
  on conflict do nothing;
  if not found then perform game_private.fail('already_answered'); end if;

  perform game_private.touch(s.id);
  return game_private.player_trivia_me(s, p);
end $$;

create or replace function game_private.player_trivia_me(s public.sessions, p public.players)
returns jsonb language sql stable as $$
  select jsonb_build_object(
    'round_id', s.current_trivia_id,
    'choice', a.choice,
    'points', case when r.status = 'revealed' and a.choice = q.correct
                   then game_private.trivia_points(r, a.answered_at)
                   when r.status = 'revealed' then 0 end)
  from (select 1) d
  left join public.trivia_rounds r on r.id = s.current_trivia_id
  left join public.trivia_questions q on q.id = r.question_id
  left join public.trivia_answers a on a.round_id = r.id and a.player_id = p.id
$$;

create or replace function public.player_trivia_state(p_code text, p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  s public.sessions;
  p public.players;
begin
  select * into s from public.sessions where public_code = upper(trim(coalesce(p_code, '')));
  if not found then perform game_private.fail('not_found'); end if;
  p := game_private.auth_player(s, p_token);
  return game_private.player_trivia_me(s, p);
end $$;

-- ---------------------------------------------------------------- question editor
create or replace function game_private.trivia_admin_json(q public.trivia_questions) returns jsonb
language sql stable as $$
  select jsonb_build_object('id', q.id, 'category', q.category, 'difficulty', q.difficulty,
                            'question', q.question, 'options', to_jsonb(q.options),
                            'correct', q.correct, 'active', q.active)
$$;

create or replace function public.admin_list_trivia(p_key text)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform game_private.auth_admin(p_key);
  return coalesce((select jsonb_agg(game_private.trivia_admin_json(q) order by q.category, q.question)
                     from public.trivia_questions q), '[]'::jsonb);
end $$;

create or replace function public.admin_save_trivia(p_key text, p_question jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_opts text[];
  q public.trivia_questions;
  v_id uuid := nullif(p_question ->> 'id', '')::uuid;
begin
  perform game_private.auth_admin(p_key);
  select array_agg(trim(x) order by ord) into v_opts
    from jsonb_array_elements_text(p_question -> 'options') with ordinality t(x, ord);
  if coalesce(array_length(v_opts, 1), 0) <> 4 or exists (select 1 from unnest(v_opts) o where o = '') then
    perform game_private.fail('four_options_required');
  end if;
  if length(trim(coalesce(p_question ->> 'question', ''))) < 5 then perform game_private.fail('question_required'); end if;
  if length(trim(coalesce(p_question ->> 'category', ''))) = 0 then perform game_private.fail('category_required'); end if;

  if v_id is null then
    insert into public.trivia_questions (category, difficulty, question, options, correct, active)
    values (trim(p_question ->> 'category'), coalesce(p_question ->> 'difficulty', 'Medium'),
            trim(p_question ->> 'question'), v_opts, (p_question ->> 'correct')::int,
            coalesce((p_question ->> 'active')::boolean, true))
    returning * into q;
  else
    update public.trivia_questions set
      category = trim(p_question ->> 'category'),
      difficulty = coalesce(p_question ->> 'difficulty', 'Medium'),
      question = trim(p_question ->> 'question'),
      options = v_opts,
      correct = (p_question ->> 'correct')::int,
      active = coalesce((p_question ->> 'active')::boolean, true)
    where id = v_id returning * into q;
    if not found then perform game_private.fail('not_found'); end if;
  end if;
  return game_private.trivia_admin_json(q);
exception when unique_violation then
  perform game_private.fail('duplicate_question');
end $$;

create or replace function public.admin_delete_trivia(p_key text, p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform game_private.auth_admin(p_key);
  -- questions already played keep their history: switch them off instead
  if exists (select 1 from public.trivia_rounds where question_id = p_id) then
    update public.trivia_questions set active = false where id = p_id;
  else
    delete from public.trivia_questions where id = p_id;
  end if;
end $$;

-- ---------------------------------------------------------------- grants
revoke all on function
  game_private.trivia_points(public.trivia_rounds, timestamptz),
  game_private.trivia_public(uuid),
  game_private.scoreboard(public.sessions),
  game_private.player_trivia_me(public.sessions, public.players),
  game_private.trivia_admin_json(public.trivia_questions)
  from public, anon, authenticated;
revoke all on function
  public.create_session(text, int, text), public.get_public_state(text),
  public.host_trivia_next(text, text, text), public.host_trivia_reveal(text, text),
  public.host_trivia_state(text, text),
  public.player_trivia_answer(text, text, uuid, int), public.player_trivia_state(text, text),
  public.admin_list_trivia(text), public.admin_save_trivia(text, jsonb), public.admin_delete_trivia(text, uuid)
  from public;
grant execute on function
  public.create_session(text, int, text), public.get_public_state(text),
  public.host_trivia_next(text, text, text), public.host_trivia_reveal(text, text),
  public.host_trivia_state(text, text),
  public.player_trivia_answer(text, text, uuid, int), public.player_trivia_state(text, text),
  public.admin_list_trivia(text), public.admin_save_trivia(text, jsonb), public.admin_delete_trivia(text, uuid)
  to anon, authenticated;
