-- Acceptance tests for the server layer. Run against a fresh database that has
-- the migrations applied (see supabase/tests/run.sh). Every check raises on
-- failure; the script ends by printing ALL ACCEPTANCE TESTS PASSED.
\set ON_ERROR_STOP 1
set client_min_messages = warning;

create temp table t (k text primary key, v text);
grant all on t to anon;

-- ------------------------------------------------------------- as anon
set role anon;

-- Direct table access is denied (RLS + no grants)
do $$ begin
  begin perform 1 from public.mysteries limit 1; raise exception 'FAIL: anon read mysteries';
  exception when insufficient_privilege then null; end;
  begin perform 1 from public.clues limit 1; raise exception 'FAIL: anon read clues';
  exception when insufficient_privilege then null; end;
  begin perform 1 from public.host_credentials limit 1; raise exception 'FAIL: anon read credentials';
  exception when insufficient_privilege then null; end;
end $$;

-- Helpers are not callable
do $$ begin
  begin perform game_private.cleanup(); raise exception 'FAIL: anon called private helper';
  exception when insufficient_privilege then null; end;
end $$;

-- A) Create a session without an account
do $$ declare r jsonb := public.create_session('competitive');
begin
  if length(r->>'code') <> 6 or length(r->>'host_credential') < 40 then raise exception 'FAIL A %', r; end if;
  insert into t values ('code', r->>'code'), ('cred', r->>'host_credential');
end $$;

-- Wrong credential is rejected
do $$ begin
  begin perform public.host_get_state((select v from t where k='code'), 'nope');
        raise exception 'FAIL: wrong credential accepted';
  exception when raise_exception then
    if sqlerrm like 'FAIL%' then raise; end if;
  end;
end $$;

-- Unknown code
do $$ begin
  if public.get_public_state('ZZZZZZ')->>'error' <> 'not_found' then raise exception 'FAIL unknown code'; end if;
end $$;

-- C) Join with a name; duplicate names (case-insensitive) rejected
do $$ declare c text := (select v from t where k='code'); a jsonb; b jsonb; s jsonb;
begin
  a := public.join_session(c, '  Ana  ');
  b := public.join_session(lower(c), 'Ben');
  insert into t values ('ana', a->>'player_id'), ('ana_tok', a->>'player_token'), ('ben', b->>'player_id');
  begin perform public.join_session(c, 'ANA'); raise exception 'FAIL duplicate name';
  exception when raise_exception then if sqlerrm <> 'name_taken' then raise; end if; end;
  begin perform public.join_session(c, '<script>'); raise exception 'FAIL bad name';
  exception when raise_exception then if sqlerrm <> 'invalid_name' then raise; end if; end;
  s := public.host_get_state(c, (select v from t where k='cred'));
  if jsonb_array_length(s->'board'->'players') <> 2 then raise exception 'FAIL C players %', s->'board'; end if;
  if public.whoami(c, a->>'player_token')->>'name' <> 'Ana' then raise exception 'FAIL whoami'; end if;
end $$;

-- D) Manually added player, spectator
do $$ declare c text := (select v from t where k='code'); cr text := (select v from t where k='cred'); r jsonb;
begin
  r := public.host_add_player(c, cr, 'Carla');
  insert into t values ('carla', r->>'player_id');
  r := public.host_add_player(c, cr, 'Viewer', true);
  insert into t values ('viewer', r->>'player_id');
end $$;

-- Timer does not start in the lobby
do $$ begin
  if public.get_public_state((select v from t where k='code'))->'session'->>'expires_at' is not null then
    raise exception 'FAIL timer started early'; end if;
end $$;

-- E) Start a mystery, award a clue → points + public clue
do $$ declare c text := (select v from t where k='code'); cr text := (select v from t where k='cred');
  h jsonb; p jsonb; clue jsonb;
begin
  perform public.host_start_mystery(c, cr, 'MS-001');
  p := public.get_public_state(c);
  if p->'session'->>'expires_at' is null then raise exception 'FAIL timer not started'; end if;
  if p->'round'->>'solution' is not null then raise exception 'FAIL solution leaked'; end if;
  if jsonb_array_length(p->'round'->'revealed_clues') <> 0 then raise exception 'FAIL clues leaked'; end if;
  if p::text like '%squirrel%' or p::text like '%extractor%' then raise exception 'FAIL secret text in public payload'; end if;

  h := public.host_get_state(c, cr);
  clue := h->'round'->'clues'->0;           -- 3 points
  insert into t values ('clue1', clue->>'id'), ('clue2', h->'round'->'clues'->1->>'id');
  perform public.host_award_clue(c, cr, (clue->>'id')::uuid, (select v from t where k='ana')::uuid);

  p := public.get_public_state(c);
  if jsonb_array_length(p->'round'->'revealed_clues') <> 1 then raise exception 'FAIL E clue not public'; end if;
  if (select (x->>'score')::int from jsonb_array_elements(p->'board'->'players') x where x->>'name'='Ana') <> 3 then
    raise exception 'FAIL E score %', p->'board'; end if;

  -- each clue only once
  begin perform public.host_award_clue(c, cr, (clue->>'id')::uuid, (select v from t where k='ben')::uuid);
        raise exception 'FAIL double award';
  exception when raise_exception then if sqlerrm <> 'clue_already_awarded' then raise; end if; end;

  -- spectators cannot receive points; competitive requires a player
  begin perform public.host_award_clue(c, cr, (select v from t where k='clue2')::uuid, (select v from t where k='viewer')::uuid);
        raise exception 'FAIL spectator scored';
  exception when raise_exception then if sqlerrm <> 'invalid_player' then raise; end if; end;
  begin perform public.host_award_clue(c, cr, (select v from t where k='clue2')::uuid, null);
        raise exception 'FAIL null player in competitive';
  exception when raise_exception then if sqlerrm <> 'player_required' then raise; end if; end;

  -- a clue from another mystery is refused
  begin perform public.host_award_clue(c, cr, gen_random_uuid(), (select v from t where k='ben')::uuid);
        raise exception 'FAIL foreign clue';
  exception when raise_exception then if sqlerrm <> 'invalid_clue' then raise; end if; end;
end $$;

-- F) Un-tick reverses exactly the original player, then it can go to someone else
do $$ declare c text := (select v from t where k='code'); cr text := (select v from t where k='cred'); p jsonb;
begin
  perform public.host_revoke_clue(c, cr, (select v from t where k='clue1')::uuid);
  perform public.host_award_clue(c, cr, (select v from t where k='clue1')::uuid, (select v from t where k='ben')::uuid);
  p := public.get_public_state(c);
  if (select (x->>'score')::int from jsonb_array_elements(p->'board'->'players') x where x->>'name'='Ana') <> 0
  or (select (x->>'score')::int from jsonb_array_elements(p->'board'->'players') x where x->>'name'='Ben') <> 3 then
    raise exception 'FAIL F %', p->'board'; end if;
  if (select (x->>'clues')::int from jsonb_array_elements(p->'board'->'players') x where x->>'name'='Ben') <> 1 then
    raise exception 'FAIL F clue count'; end if;
end $$;

-- Bonuses: wrong guess (host decides), solve, reveal; reversing a penalty
do $$ declare c text := (select v from t where k='code'); cr text := (select v from t where k='cred');
  p jsonb; h jsonb; ev uuid;
begin
  perform public.host_award_bonus(c, cr, 'wrong_guess', (select v from t where k='carla')::uuid);
  h := public.host_get_state(c, cr);
  ev := (h->'events'->0->>'id')::uuid;
  perform public.host_reverse_event(c, cr, ev);
  begin perform public.host_reverse_event(c, cr, ev); raise exception 'FAIL double reverse';
  exception when raise_exception then if sqlerrm <> 'already_reversed' then raise; end if; end;

  perform public.host_award_bonus(c, cr, 'solve', (select v from t where k='ana')::uuid);
  begin perform public.host_award_bonus(c, cr, 'solve', (select v from t where k='ben')::uuid);
        raise exception 'FAIL double solve';
  exception when raise_exception then if sqlerrm <> 'already_solved' then raise; end if; end;

  p := public.get_public_state(c);
  if p->'round'->>'solution' is not null then raise exception 'FAIL solution before reveal'; end if;
  perform public.host_reveal_solution(c, cr);
  p := public.get_public_state(c);
  if p->'round'->>'solution' not like '%squirrel%' then raise exception 'FAIL reveal'; end if;
  if (select (x->>'score')::int from jsonb_array_elements(p->'board'->'players') x where x->>'name'='Carla') <> 0 then
    raise exception 'FAIL penalty reversal'; end if;
end $$;

-- G) Scores persist across mysteries; new mystery hides its own secrets
do $$ declare c text := (select v from t where k='code'); cr text := (select v from t where k='cred'); p jsonb;
begin
  perform public.host_close_mystery(c, cr);
  perform public.host_start_mystery(c, cr, 'MS-002');
  p := public.get_public_state(c);
  if (p->'round'->>'seq')::int <> 2 then raise exception 'FAIL G seq'; end if;
  if p->'round'->>'solution' is not null then raise exception 'FAIL G solution'; end if;
  if (select (x->>'score')::int from jsonb_array_elements(p->'board'->'players') x where x->>'name'='Ana') <> 15 then
    raise exception 'FAIL G persist %', p->'board'; end if;
end $$;

-- Manual player identity link: code → request → host approval
do $$ declare c text := (select v from t where k='code'); cr text := (select v from t where k='cred');
  lc jsonb; rq jsonb; h jsonb;
begin
  begin perform public.host_create_link_code(c, cr, (select v from t where k='ana')::uuid);
        raise exception 'FAIL link code for web player';
  exception when raise_exception then if sqlerrm <> 'invalid_player' then raise; end if; end;

  lc := public.host_create_link_code(c, cr, (select v from t where k='carla')::uuid);
  if public.request_link(c, '000000x')->>'error' <> 'invalid_code' then raise exception 'FAIL bad link code'; end if;
  rq := public.request_link(c, lc->>'link_code');
  if rq->>'name' <> 'Carla' then raise exception 'FAIL link name %', rq; end if;
  if public.whoami(c, rq->>'claim_token')->>'status' <> 'pending' then raise exception 'FAIL pending'; end if;
  -- code is single-use
  if public.request_link(c, lc->>'link_code')->>'error' <> 'invalid_code' then raise exception 'FAIL reuse'; end if;

  h := public.host_get_state(c, cr);
  perform public.host_resolve_link(c, cr, (h->'link_requests'->0->>'id')::uuid, true);
  if public.whoami(c, rq->>'claim_token')->>'name' <> 'Carla' then raise exception 'FAIL link approve'; end if;
end $$;

-- Rename / remove
do $$ declare c text := (select v from t where k='code'); cr text := (select v from t where k='cred');
begin
  begin perform public.host_rename_player(c, cr, (select v from t where k='ben')::uuid, 'ana');
        raise exception 'FAIL rename dup';
  exception when raise_exception then if sqlerrm <> 'name_taken' then raise; end if; end;
  perform public.host_rename_player(c, cr, (select v from t where k='ben')::uuid, 'Benji');
  perform public.host_remove_player(c, cr, (select v from t where k='viewer')::uuid);
  -- the removed name is free again
  perform public.host_add_player(c, cr, 'viewer');
end $$;

-- H) Manual end: results, and no further changes
do $$ declare c text := (select v from t where k='code'); cr text := (select v from t where k='cred'); p jsonb;
begin
  perform public.host_end_session(c, cr);
  p := public.get_public_state(c);
  if p->'session'->>'status' <> 'ended' or p->'session'->>'end_reason' <> 'host' then raise exception 'FAIL H status'; end if;
  if p->'board'->'winners' <> '["Ana"]'::jsonb then raise exception 'FAIL H winners %', p->'board'->'winners'; end if;
  begin perform public.host_add_player(c, cr, 'Late'); raise exception 'FAIL change after end';
  exception when raise_exception then if sqlerrm <> 'session_ended' then raise; end if; end;
  begin perform public.join_session(c, 'Late'); raise exception 'FAIL join after end';
  exception when raise_exception then if sqlerrm <> 'session_ended' then raise; end if; end;
  -- host can still read final state
  perform public.host_get_state(c, cr);
end $$;

-- Ties → shared victory; cooperative null scorer
do $$ declare r jsonb; c text; cr text; h jsonb; a jsonb; b jsonb; p jsonb;
begin
  r := public.create_session('competitive'); c := r->>'code'; cr := r->>'host_credential';
  a := public.join_session(c, 'Xavi'); b := public.join_session(c, 'Yara');
  perform public.host_start_mystery(c, cr, 'MS-003');
  h := public.host_get_state(c, cr);
  -- clue 1 and clue 2 are both worth 3
  perform public.host_award_clue(c, cr, (h->'round'->'clues'->0->>'id')::uuid, (a->>'player_id')::uuid);
  perform public.host_award_clue(c, cr, (h->'round'->'clues'->1->>'id')::uuid, (b->>'player_id')::uuid);
  perform public.host_end_session(c, cr);
  p := public.get_public_state(c);
  if p->'board'->'winners' <> '["Xavi", "Yara"]'::jsonb then raise exception 'FAIL tie %', p->'board'->'winners'; end if;

  r := public.create_session('cooperative', 10); c := r->>'code'; cr := r->>'host_credential';
  perform public.host_start_mystery(c, cr, 'MS-004');
  h := public.host_get_state(c, cr);
  perform public.host_award_clue(c, cr, (h->'round'->'clues'->0->>'id')::uuid, null);
  perform public.host_award_bonus(c, cr, 'solve', null);
  p := public.get_public_state(c);
  if (p->'board'->>'team_score')::int <> 18 or (p->'board'->>'team_success')::boolean is not true then
    raise exception 'FAIL coop %', p->'board'; end if;
  insert into t values ('coop', c), ('coop_cred', cr);
end $$;

reset role;

-- H) 60-minute limit: simulate the clock passing
update public.sessions set expires_at = now() - interval '1 second'
 where public_code = (select v from t where k='coop');

set role anon;
do $$ declare c text := (select v from t where k='coop'); p jsonb;
begin
  p := public.get_public_state(c);
  if p->'session'->>'status' <> 'ended' or p->'session'->>'end_reason' <> 'time_limit' then
    raise exception 'FAIL time limit %', p->'session'; end if;
  if (p->'board'->>'team_score')::int <> 18 then raise exception 'FAIL results kept'; end if;
  begin perform public.host_award_bonus(c, (select v from t where k='coop_cred'), 'partial', null);
        raise exception 'FAIL change after expiry';
  exception when raise_exception then if sqlerrm <> 'session_ended' then raise; end if; end;
end $$;

-- Rate limiting on code guessing
do $$ declare i int;
begin
  for i in 1..40 loop
    begin perform public.get_public_state('NOPE' || i);
    exception when raise_exception then
      if sqlerrm = 'rate_limited' and i >= 25 then return; end if; raise;
    end;
  end loop;
  raise exception 'FAIL no rate limit';
end $$;
reset role;

-- Realtime broadcasts carry no game data
do $$ begin
  if exists (select 1 from realtime.sent where payload ?| array['solution','clues','round','board']) then
    raise exception 'FAIL broadcast payload carries data'; end if;
  if not exists (select 1 from realtime.sent where event = 'state_changed' and not private) then
    raise exception 'FAIL no broadcast'; end if;
end $$;

-- Story Editor
select game_private.set_admin_key('test-admin-key-0123456789');
set role anon;
do $$ declare r jsonb; m jsonb; first_clue text; m_id text; next_id text; begin
  begin perform public.admin_list_mysteries('wrong'); raise exception 'FAIL admin with wrong key';
  exception when raise_exception then if sqlerrm <> 'not_admin' then raise; end if; end;
  if jsonb_array_length(public.admin_list_mysteries('test-admin-key-0123456789')) < 6 then raise exception 'FAIL admin list'; end if;

  select 'MS-' || lpad((max(substring(e->>'id' from 4)::int) + 1)::text, 3, '0') into next_id
    from jsonb_array_elements(public.admin_list_mysteries('test-admin-key-0123456789')) e;
  -- create
  m := public.admin_save_mystery('test-admin-key-0123456789', jsonb_build_object(
    'title', 'The Test Case', 'category', 'Office', 'difficulty', 'Easy',
    'prompt', 'Something odd happened in the office kitchen this morning.',
    'solution', 'Someone left the fridge door open overnight.',
    'clues', jsonb_build_array(
       jsonb_build_object('text', 'It involves the fridge.', 'points', 3),
       jsonb_build_object('text', 'It happened overnight.', 'points', 2),
       jsonb_build_object('text', 'Nobody did it on purpose.', 'points', 2))));
  if m->>'id' <> next_id or jsonb_array_length(m->'clues') <> 3 then raise exception 'FAIL create %', m; end if;
  first_clue := m->'clues'->0->>'id';
  m_id := m->>'id';

  -- edit: reorder, change points, drop one clue, add one
  m := public.admin_save_mystery('test-admin-key-0123456789', jsonb_build_object(
    'id', m_id, 'title', 'The Test Case', 'category', 'Office', 'difficulty', 'Medium',
    'prompt', 'Something odd happened in the office kitchen this morning.',
    'solution', 'Someone left the fridge door open overnight.', 'active', false,
    'clues', jsonb_build_array(
       jsonb_build_object('text', 'Nobody did it on purpose.', 'points', 2),
       jsonb_build_object('id', first_clue, 'text', 'It involves the fridge.', 'points', 5),
       jsonb_build_object('text', 'The door was left open.', 'points', 3))));
  if m->'clues'->1->>'id' <> first_clue or (m->'clues'->1->>'points')::int <> 5
     or m->>'difficulty' <> 'Medium' or (m->>'active')::boolean then raise exception 'FAIL edit %', m; end if;

  -- validation
  begin perform public.admin_save_mystery('test-admin-key-0123456789', jsonb_build_object(
      'title', 'x', 'category', 'y', 'difficulty', 'Easy', 'prompt', 'too short', 'solution', 'too short',
      'clues', '[]'::jsonb)); raise exception 'FAIL validation';
  exception when raise_exception then if sqlerrm not like 'invalid_%' then raise; end if; end;

  -- image round trip
  r := public.admin_upload_image('test-admin-key-0123456789', m_id, 'image/png', encode('fakepng'::bytea, 'base64'));
  if r->>'image' not like 'db:' || m_id || ':%' then raise exception 'FAIL image path'; end if;
  if decode(public.get_mystery_image(m_id)->>'data', 'base64') <> 'fakepng'::bytea then raise exception 'FAIL image data'; end if;

  -- archived mysteries can't be started
  r := public.create_session('competitive');
  begin perform public.host_start_mystery(r->>'code', r->>'host_credential', m_id); raise exception 'FAIL archived started';
  exception when raise_exception then if sqlerrm <> 'invalid_mystery' then raise; end if; end;

  -- played mysteries can't be deleted; unplayed can
  begin perform public.admin_delete_mystery('test-admin-key-0123456789', 'MS-001'); raise exception 'FAIL deleted played';
  exception when raise_exception then if sqlerrm <> 'mystery_used' then raise; end if; end;
  perform public.admin_delete_mystery('test-admin-key-0123456789', m_id);
end $$;
reset role;

-- Buying clues: competitive only, costs the clue's points, buyer-only, host can refund
delete from public.rate_limits;
set role anon;
do $$ declare r jsonb; c text; cred text; ana text; ben text; sam text; st jsonb; shop jsonb; ev text; co jsonb;
begin
  r := public.create_session('competitive'); c := r->>'code'; cred := r->>'host_credential';
  insert into t values ('shop_code', c);
  ana := public.join_session(c, 'Ana')->>'player_token';
  ben := public.join_session(c, 'Ben')->>'player_token';
  sam := public.join_session(c, 'Sam', true)->>'player_token';

  shop := public.player_get_shop(c, ana);
  if (shop->>'can_buy')::boolean or shop->>'blocked_reason' <> 'no_mystery' then raise exception 'FAIL shop before mystery %', shop; end if;
  perform public.host_start_mystery(c, cred, 'MS-001');

  -- no points yet
  shop := public.player_get_shop(c, ana);
  if (shop->>'next_cost')::int <> 3 or shop->>'blocked_reason' <> 'not_enough_points' then raise exception 'FAIL shop broke %', shop; end if;
  begin perform public.player_buy_clue(c, ana); raise exception 'FAIL bought with no points';
  exception when raise_exception then if sqlerrm <> 'not_enough_points' then raise; end if; end;

  st := public.host_get_state(c, cred);
  perform public.host_award_bonus(c, cred, 'partial', (select (x->>'id')::uuid from jsonb_array_elements(st->'board'->'players') x where x->>'name' = 'Ana'));
  perform public.host_award_bonus(c, cred, 'partial', (select (x->>'id')::uuid from jsonb_array_elements(st->'board'->'players') x where x->>'name' = 'Ana'));

  -- buy the first two clues in story order (3 points each), from 10 points
  shop := public.player_buy_clue(c, ana);
  if (shop->>'score')::int <> 7 or jsonb_array_length(shop->'bought') <> 1
     or shop->'bought'->0->>'text' <> (st->'round'->'clues'->0->>'text') then raise exception 'FAIL first buy %', shop; end if;
  shop := public.player_buy_clue(c, ana);
  if (shop->>'score')::int <> 4 or jsonb_array_length(shop->'bought') <> 2 then raise exception 'FAIL second buy %', shop; end if;

  -- private: not revealed publicly, other players don't see it
  if jsonb_array_length(public.get_public_state(c)->'round'->'revealed_clues') <> 0 then raise exception 'FAIL bought clue went public'; end if;
  shop := public.player_get_shop(c, ben);
  if jsonb_array_length(shop->'bought') <> 0 or (shop->>'next_cost')::int <> 3 then raise exception 'FAIL Ben sees Ana clue %', shop; end if;

  -- a clue found in play is skipped by the shop
  st := public.host_get_state(c, cred);
  perform public.host_award_clue(c, cred, (st->'round'->'clues'->0->>'id')::uuid,
    (select (x->>'id')::uuid from jsonb_array_elements(st->'board'->'players') x where x->>'name' = 'Ben'));
  shop := public.player_get_shop(c, ben);
  if shop->>'blocked_reason' is not null or shop->>'next_cost' is null
     or (shop->>'next_cost')::int <> (st->'round'->'clues'->1->>'points')::int then raise exception 'FAIL skip found clue %', shop; end if;

  -- host sees who bought what; refund restores points and the clue
  st := public.host_get_state(c, cred);
  if st->'round'->'clues'->1->'bought_by' <> '["Ana"]'::jsonb then raise exception 'FAIL bought_by %', st->'round'->'clues'->1; end if;
  select e->>'id' into ev from jsonb_array_elements(st->'events') e
   where e->>'reason' = 'purchase' and e->>'player' = 'Ana' order by e->>'created_at' desc limit 1;
  perform public.host_reverse_event(c, cred, ev::uuid);
  shop := public.player_get_shop(c, ana);
  if (shop->>'score')::int <> 7 or jsonb_array_length(shop->'bought') <> 1 or (shop->>'can_buy')::boolean is not true then raise exception 'FAIL refund %', shop; end if;

  -- spectators, strangers and cooperative games can't buy
  begin perform public.player_buy_clue(c, sam); raise exception 'FAIL spectator bought';
  exception when raise_exception then if sqlerrm <> 'spectators_cannot_buy' then raise; end if; end;
  begin perform public.player_get_shop(c, 'not-a-token'); raise exception 'FAIL stranger';
  exception when raise_exception then if sqlerrm <> 'not_joined' then raise; end if; end;
  co := public.create_session('cooperative');
  if public.player_get_shop(co->>'code', public.join_session(co->>'code', 'Cy')->>'player_token')->>'blocked_reason' <> 'cooperative'
    then raise exception 'FAIL coop shop'; end if;
  begin perform 1 from public.clue_purchases; raise exception 'FAIL anon read purchases';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Trivia Battle: one open question, answer once, speed-based points on reveal only
delete from public.rate_limits;
set role anon;
do $$ declare r jsonb; c text; cred text; ana text; ben text; sam text; st jsonb; pub jsonb; me jsonb; hs jsonb; v_right int; v_round uuid; co jsonb; m jsonb; q jsonb;
begin
  r := public.create_session('competitive', 60, 'trivia_battle'); c := r->>'code'; cred := r->>'host_credential';
  insert into t values ('trivia_code', c);
  ana := public.join_session(c, 'Ana')->>'player_token';
  ben := public.join_session(c, 'Ben')->>'player_token';
  sam := public.join_session(c, 'Sam', true)->>'player_token';
  if public.get_public_state(c)->'session'->>'game' <> 'trivia_battle' then raise exception 'FAIL game type'; end if;
  if public.player_trivia_state(c, ana)->>'round_id' is not null then raise exception 'FAIL round before start'; end if;

  begin perform public.host_trivia_next(c, cred, 'No such category'); raise exception 'FAIL empty category';
  exception when raise_exception then if sqlerrm <> 'no_questions_left' then raise; end if; end;

  perform public.host_trivia_next(c, cred);
  pub := public.get_public_state(c)->'trivia';
  if extract(epoch from ((pub->>'closes_at')::timestamptz - (pub->>'opened_at')::timestamptz)) <> 12 then raise exception 'FAIL default 12 seconds'; end if;
  if pub->>'status' <> 'open' or jsonb_array_length(pub->'options') <> 4 or pub->'correct' <> 'null'::jsonb or pub->'counts' <> 'null'::jsonb
    then raise exception 'FAIL public question leaks or malformed %', pub; end if;
  if (public.get_public_state(c)->'session'->>'started_at') is null then raise exception 'FAIL timer not started'; end if;
  begin perform public.host_trivia_next(c, cred); raise exception 'FAIL two open questions';
  exception when raise_exception then if sqlerrm <> 'question_open' then raise; end if; end;

  hs := public.host_trivia_state(c, cred); v_right := (hs->>'correct')::int; v_round := (pub->>'id')::uuid;
  me := public.player_trivia_answer(c, ana, v_round, v_right);
  if (me->>'choice')::int <> v_right or me->'points' <> 'null'::jsonb then raise exception 'FAIL answer echo %', me; end if;
  perform public.player_trivia_answer(c, ben, v_round, (v_right + 1) % 4);
  begin perform public.player_trivia_answer(c, ana, v_round, 0); raise exception 'FAIL answered twice';
  exception when raise_exception then if sqlerrm <> 'already_answered' then raise; end if; end;
  begin perform public.player_trivia_answer(c, sam, v_round, 0); raise exception 'FAIL spectator answered';
  exception when raise_exception then if sqlerrm <> 'spectators_cannot_answer' then raise; end if; end;
  begin perform public.player_trivia_answer(c, ana, v_round, 7); raise exception 'FAIL bad choice';
  exception when raise_exception then if sqlerrm <> 'invalid_choice' then raise; end if; end;
  if (public.get_public_state(c)->'trivia'->>'answered')::int <> 2 or jsonb_array_length(public.host_trivia_state(c, cred)->'answered') <> 2
    then raise exception 'FAIL answered count'; end if;
  -- no points before reveal
  if exists (select 1 from jsonb_array_elements(public.get_public_state(c)->'board'->'players') x where (x->>'score')::int <> 0)
    then raise exception 'FAIL points before reveal'; end if;

  perform public.host_trivia_reveal(c, cred);
  st := public.get_public_state(c); pub := st->'trivia';
  if (pub->>'correct')::int <> v_right or pub->'fastest'->>'name' <> 'Ana' then raise exception 'FAIL reveal %', pub; end if;
  if (select sum(x::int) from jsonb_array_elements_text(pub->'counts') x) <> 2 then raise exception 'FAIL counts %', pub->'counts'; end if;
  if (select (x->>'score')::int from jsonb_array_elements(st->'board'->'players') x where x->>'name' = 'Ana') not between 9 and 10
     or (select (x->>'correct')::int from jsonb_array_elements(st->'board'->'players') x where x->>'name' = 'Ana') <> 1
     or (select (x->>'score')::int from jsonb_array_elements(st->'board'->'players') x where x->>'name' = 'Ben') <> 0
    then raise exception 'FAIL scores %', st->'board'; end if;
  if (public.player_trivia_state(c, ana)->>'points')::int not between 9 and 10 or (public.player_trivia_state(c, ben)->>'points')::int <> 0
    then raise exception 'FAIL personal result'; end if;
  begin perform public.player_trivia_answer(c, ben, v_round, v_right); raise exception 'FAIL answer after reveal';
  exception when raise_exception then if sqlerrm <> 'question_closed' then raise; end if; end;
  begin perform public.host_trivia_reveal(c, cred); raise exception 'FAIL double reveal';
  exception when raise_exception then if sqlerrm <> 'no_open_question' then raise; end if; end;

  -- the host picks the time per question, within 8 to 30 seconds
  begin perform public.host_trivia_next(c, cred, null, 5); raise exception 'FAIL 5 seconds';
  exception when raise_exception then if sqlerrm <> 'invalid_seconds' then raise; end if; end;

  -- a question never repeats in a session; a category filter works
  perform public.host_trivia_next(c, cred, 'Space', 8);
  pub := public.get_public_state(c)->'trivia';
  if extract(epoch from ((pub->>'closes_at')::timestamptz - (pub->>'opened_at')::timestamptz)) <> 8 then raise exception 'FAIL chosen seconds'; end if;
  pub := public.get_public_state(c)->'trivia';
  if pub->>'category' <> 'Space' or (pub->>'seq')::int <> 2 then raise exception 'FAIL category pick %', pub; end if;

  -- mystery sessions can't run trivia; cooperative trivia adds to the team score
  begin perform public.host_trivia_next(public.create_session('competitive')->>'code', 'x'); raise exception 'FAIL';
  exception when raise_exception then if sqlerrm <> 'not_authorized' then raise; end if; end;
  co := public.create_session('cooperative', 30, 'trivia_battle');
  perform public.join_session(co->>'code', 'Cy');
  perform public.host_trivia_next(co->>'code', co->>'host_credential');
  hs := public.host_trivia_state(co->>'code', co->>'host_credential');
  perform public.player_trivia_answer(co->>'code', (public.join_session(co->>'code', 'Di')->>'player_token'),
    (public.get_public_state(co->>'code')->'trivia'->>'id')::uuid, (hs->>'correct')::int);
  perform public.host_trivia_reveal(co->>'code', co->>'host_credential');
  if (public.get_public_state(co->>'code')->'board'->>'team_score')::int < 5 then raise exception 'FAIL coop team score'; end if;

  m := public.create_session('competitive');
  begin perform public.host_trivia_next(m->>'code', m->>'host_credential'); raise exception 'FAIL trivia in mystery';
  exception when raise_exception then if sqlerrm <> 'wrong_game' then raise; end if; end;
  begin perform public.create_session('competitive', 60, 'chess'); raise exception 'FAIL bad game';
  exception when raise_exception then if sqlerrm <> 'invalid_game' then raise; end if; end;

  -- question editor
  q := public.admin_save_trivia('test-admin-key-0123456789',
        '{"category":"Office","difficulty":"Easy","question":"What colour is a typical sticky note?","options":["Yellow","Black","Grey","Silver"],"correct":0}');
  if q->>'id' is null then raise exception 'FAIL save trivia'; end if;
  q := public.admin_save_trivia('test-admin-key-0123456789', q || '{"correct":1}');
  if (q->>'correct')::int <> 1 then raise exception 'FAIL update trivia'; end if;
  begin perform public.admin_save_trivia('test-admin-key-0123456789', '{"category":"X","question":"Too few options?","options":["a","b"],"correct":0}');
    raise exception 'FAIL three options';
  exception when raise_exception then if sqlerrm <> 'four_options_required' then raise; end if; end;
  begin perform public.admin_list_trivia('wrong'); raise exception 'FAIL admin auth';
  exception when raise_exception then if sqlerrm <> 'not_admin' then raise; end if; end;
  if jsonb_array_length(public.admin_list_trivia('test-admin-key-0123456789')) <> 126 then raise exception 'FAIL starter + Christmas packs'; end if;
  perform public.admin_delete_trivia('test-admin-key-0123456789', (q->>'id')::uuid);
  if jsonb_array_length(public.admin_list_trivia('test-admin-key-0123456789')) <> 125 then raise exception 'FAIL delete trivia'; end if;
  if (select count(*) from jsonb_array_elements(public.admin_list_trivia('test-admin-key-0123456789')) x where x->>'category' = 'Christmas') <> 25
    then raise exception 'FAIL Christmas pack'; end if;
  begin perform 1 from public.trivia_questions; raise exception 'FAIL anon read questions';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Too late: answers after the buzzer (plus 1 s grace) are refused
do $$ declare c text := (select v from t where k='trivia_code'); rid uuid; tok text;
begin
  update public.trivia_rounds set closes_at = now() - interval '5 seconds'
   where session_id = (select id from public.sessions where public_code = c) and status = 'open' returning id into rid;
  set local role anon;
  tok := public.join_session(c, 'Late')->>'player_token';
  begin perform public.player_trivia_answer(c, tok, rid, 0); raise exception 'FAIL late answer';
  exception when raise_exception then if sqlerrm <> 'too_late' then raise; end if; end;
end $$;
reset role;

-- Trivia points: 10 at the start, 2 at the buzzer, linear in between
do $$ declare r public.trivia_rounds;
begin
  r.opened_at := now(); r.closes_at := now() + interval '12 seconds';
  if game_private.trivia_points(r, r.opened_at) <> 10 or game_private.trivia_points(r, r.closes_at) <> 2
     or game_private.trivia_points(r, r.opened_at + interval '6 seconds') <> 6
    then raise exception 'FAIL points curve'; end if;
end $$;

-- Switch game: same code, players and clock; points reset; works both ways
delete from public.rate_limits;
set role anon;
do $$ declare r jsonb; c text; cred text; ana text; st jsonb; exp1 text; v_round uuid; hs jsonb;
begin
  r := public.create_session('competitive'); c := r->>'code'; cred := r->>'host_credential';
  insert into t values ('switch_code', c);
  ana := public.join_session(c, 'Ana')->>'player_token';
  perform public.join_session(c, 'Ben');
  perform public.host_start_mystery(c, cred, 'MS-004');
  st := public.host_get_state(c, cred);
  perform public.host_award_clue(c, cred, (st->'round'->'clues'->0->>'id')::uuid,
    (select (x->>'id')::uuid from jsonb_array_elements(st->'board'->'players') x where x->>'name' = 'Ana'));
  perform public.host_award_bonus(c, cred, 'partial', (select (x->>'id')::uuid from jsonb_array_elements(st->'board'->'players') x where x->>'name' = 'Ana'));
  perform public.player_buy_clue(c, ana);
  exp1 := public.get_public_state(c)->'session'->>'expires_at';

  begin perform public.host_switch_game(c, cred, 'mystery_stories'); raise exception 'FAIL same game';
  exception when raise_exception then if sqlerrm <> 'same_game' then raise; end if; end;
  begin perform public.host_switch_game(c, 'wrong', 'trivia_battle'); raise exception 'FAIL auth';
  exception when raise_exception then if sqlerrm <> 'not_authorized' then raise; end if; end;

  perform public.host_switch_game(c, cred, 'trivia_battle');
  st := public.get_public_state(c);
  if st->'session'->>'game' <> 'trivia_battle' or st->'session'->>'code' <> c then raise exception 'FAIL switched %', st->'session'; end if;
  if st->'session'->>'expires_at' <> exp1 or st->'session'->>'status' <> 'active' then raise exception 'FAIL clock kept'; end if;
  if st->'round' <> 'null'::jsonb or st->'trivia' <> 'null'::jsonb then raise exception 'FAIL old round cleared'; end if;
  if jsonb_array_length(st->'board'->'players') <> 2 or exists (select 1 from jsonb_array_elements(st->'board'->'players') x where (x->>'score')::int <> 0)
    then raise exception 'FAIL players kept, points reset %', st->'board'; end if;
  if (st->'board'->>'mysteries_played')::int <> 0 then raise exception 'FAIL counts reset'; end if;
  if public.whoami(c, ana)->>'name' <> 'Ana' then raise exception 'FAIL player token still valid'; end if;
  if jsonb_array_length(public.host_get_state(c, cred)->'events') <> 0 then raise exception 'FAIL score history reset'; end if;

  -- play a trivia question, then switch back mid-question
  perform public.host_trivia_next(c, cred);
  v_round := (public.get_public_state(c)->'trivia'->>'id')::uuid;
  hs := public.host_trivia_state(c, cred);
  perform public.player_trivia_answer(c, ana, v_round, (hs->>'correct')::int);
  perform public.host_trivia_reveal(c, cred);
  if (public.get_public_state(c)->'board'->>'questions_played')::int <> 1 then raise exception 'FAIL questions count'; end if;
  perform public.host_trivia_next(c, cred);
  perform public.host_switch_game(c, cred, 'mystery_stories');
  st := public.get_public_state(c);
  if st->'session'->>'game' <> 'mystery_stories' or (st->'board'->>'questions_played')::int <> 0
     or exists (select 1 from jsonb_array_elements(st->'board'->'players') x where (x->>'score')::int <> 0)
    then raise exception 'FAIL switch back %', st; end if;
  perform public.host_start_mystery(c, cred, 'MS-001');
  if (public.get_public_state(c)->'board'->>'mysteries_played')::int <> 1 then raise exception 'FAIL new mystery count'; end if;

  perform public.host_end_session(c, cred);
  begin perform public.host_switch_game(c, cred, 'trivia_battle'); raise exception 'FAIL switch after end';
  exception when raise_exception then if sqlerrm <> 'session_ended' then raise; end if; end;
end $$;
reset role;

-- Waiting room: create without a game, pick one later, go back between games
delete from public.rate_limits;
set role anon;
do $$ declare r jsonb; c text; cred text; st jsonb;
begin
  r := public.create_session('competitive', 60, 'waiting_room'); c := r->>'code'; cred := r->>'host_credential';
  insert into t values ('waiting_code', c);
  perform public.join_session(c, 'Ana');
  st := public.get_public_state(c);
  if st->'session'->>'game' <> 'waiting_room' or st->'session'->>'started_at' is not null then raise exception 'FAIL waiting room %', st->'session'; end if;
  begin perform public.host_trivia_next(c, cred); raise exception 'FAIL trivia in waiting room';
  exception when raise_exception then if sqlerrm <> 'wrong_game' then raise; end if; end;
  perform public.host_switch_game(c, cred, 'trivia_battle');
  if public.get_public_state(c)->'session'->>'started_at' is not null then raise exception 'FAIL clock started by picking a game'; end if;
  perform public.host_trivia_next(c, cred);
  if public.get_public_state(c)->'session'->>'started_at' is null then raise exception 'FAIL clock not started'; end if;
  perform public.host_switch_game(c, cred, 'waiting_room');
  st := public.get_public_state(c);
  if st->'session'->>'game' <> 'waiting_room' or st->'trivia' <> 'null'::jsonb or jsonb_array_length(st->'board'->'players') <> 1
    then raise exception 'FAIL back to waiting room %', st; end if;
  perform public.host_switch_game(c, cred, 'mystery_stories');
  if public.get_public_state(c)->'session'->>'game' <> 'mystery_stories' then raise exception 'FAIL pick mystery'; end if;
end $$;
reset role;

-- Housekeeping: a finished session with players, awards and reversals deletes cleanly
update public.sessions set created_at = now() - interval '8 days' where public_code in (select v from t where k in ('code', 'shop_code', 'trivia_code', 'switch_code', 'waiting_code'));
select game_private.cleanup();
do $$ begin
  if exists (select 1 from public.sessions where public_code in (select v from t where k in ('code', 'shop_code', 'trivia_code', 'switch_code', 'waiting_code'))) then
    raise exception 'FAIL cleanup did not delete old session'; end if;
end $$;

select 'ALL ACCEPTANCE TESTS PASSED' as result;
