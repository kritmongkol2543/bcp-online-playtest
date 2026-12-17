BEGIN;
-- Candidate rollback. Refuses active rooms. Does not remove any source/action/history rows.
DO $guard$ BEGIN IF EXISTS (SELECT 1 FROM public.bcp_web_rooms WHERE status IN ('lobby','playing')) THEN RAISE EXCEPTION 'BCP_ACTIVE_ROOMS_BLOCK_ROLLBACK'; END IF; END $guard$;
CREATE OR REPLACE FUNCTION bcp_private.web_lock_round_internal(p_room_id uuid, p_actor_member_id uuid, p_require_ready boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_ready integer;
  v_roles integer;
  v_has_twist boolean;
  v_round_loss integer:=0;
  v_bc_after integer;
  v_cash_used bigint:=0;
  v_cash_after bigint;
  v_outcome text;
  v_chp record;
  v_deck public.bcp_web_decks;
  v_expected_count integer;
  v_active_count integer;
  v_missing_loss integer;
  v_wasted_loss integer;
  v_chp_loss integer;
  v_missing_cards jsonb;
  v_wasted_cards jsonb;
  v_expected_details jsonb:='[]'::jsonb;
  v_extra_chps jsonb:='[]'::jsonb;
  v_details jsonb;
  v_result public.bcp_web_round_results;
  v_next_round smallint;
begin
  select * into v_room
  from public.bcp_web_rooms
  where id=p_room_id
  for update;

  if v_room.id is null or v_room.status<>'playing' then
    raise exception 'GAME_NOT_PLAYING';
  end if;

  if exists(
    select 1
    from public.bcp_web_round_results
    where room_id=p_room_id and round_no=v_room.current_round
  ) then
    raise exception 'ROUND_ALREADY_LOCKED';
  end if;

  select count(*) into v_roles
  from public.bcp_web_members
  where room_id=p_room_id and role_key is not null;

  if v_roles<>7 then
    raise exception 'ALL_7_ROLES_REQUIRED';
  end if;

  if p_require_ready then
    select count(*) into v_ready
    from public.bcp_web_members
    where room_id=p_room_id
      and role_key is not null
      and ready_to_lock;
    if v_ready<>7 then
      raise exception 'ALL_7_PLAYERS_MUST_BE_READY';
    end if;
  end if;

  select (twist_story is not null and btrim(twist_story)<>'')
  into v_has_twist
  from bcp_private.scenario_rounds
  where scenario_set=v_room.scenario_set
    and round_no=v_room.current_round;

  if coalesce(v_has_twist,false) and not v_room.twist_revealed and not (v_room.scenario_set=3 and v_room.current_round=3) then
    raise exception 'TWIST_MUST_BE_REVEALED_BEFORE_LOCK';
  end if;

  for v_chp in
    select *
    from bcp_private.scenario_chps s
    where s.scenario_set=v_room.scenario_set
      and s.round_no=v_room.current_round
      and (
        s.source='Base'
        or (v_room.twist_revealed and s.source in ('Twist','Base + Twist Upgrade'))
      )
    order by s.site,s.chp_code
  loop
    v_deck:=null;
    v_missing_loss:=0;
    v_wasted_loss:=0;
    v_chp_loss:=0;
    v_missing_cards:='[]'::jsonb;
    v_wasted_cards:='[]'::jsonb;

    select count(*) into v_expected_count
    from bcp_private.scenario_actions sa
    where sa.scenario_set=v_room.scenario_set
      and sa.round_no=v_room.current_round
      and sa.site=v_chp.site
      and sa.chp_code=v_chp.chp_code
      and (sa.source=v_chp.source or (v_room.scenario_set=3 and v_room.current_round=3 and v_room.twist_revealed and v_chp.source='Base' and sa.source='Twist'));

    select count(*) into v_active_count
    from public.bcp_web_placements p
    join bcp_private.action_master a on a.card_key=p.card_key
    where p.room_id=p_room_id
      and p.round_no=v_room.current_round
      and p.site=v_chp.site
      and p.removed_at is null
      and a.chp_code=v_chp.chp_code;

    select * into v_deck
    from public.bcp_web_decks d
    where d.room_id=p_room_id
      and d.round_no=v_room.current_round
      and d.site=v_chp.site
      and d.chp_code=v_chp.chp_code
    limit 1;

    if v_expected_count=0 then
      -- Some source CHP/levels intentionally require no Action Cards.
      v_chp_loss:=0;
    elsif v_active_count=0 then
      -- No response at all for an expected CHP = full failure.
      v_missing_loss:=v_chp.full_failure_loss;
      v_chp_loss:=v_chp.full_failure_loss;
      -- ARV-29 has optional escalation actions: never penalize untriggered cards.
      if v_room.scenario_set=3 then
        select least(12,coalesce(sum(sa.bc_loss),0))::integer into v_chp_loss
        from bcp_private.scenario_actions sa
        where sa.scenario_set=v_room.scenario_set
          and sa.round_no=v_room.current_round
          and sa.site=v_chp.site
          and sa.chp_code=v_chp.chp_code
          and (sa.source=v_chp.source or
            (v_room.current_round=3 and v_room.twist_revealed
             and v_chp.source='Base' and sa.source='Twist'));
        v_missing_loss:=v_chp_loss;
      end if;

      select coalesce(jsonb_agg(sa.card_key order by sa.seq),'[]'::jsonb)
      into v_missing_cards
      from bcp_private.scenario_actions sa
      where sa.scenario_set=v_room.scenario_set
        and sa.round_no=v_room.current_round
        and sa.site=v_chp.site
        and sa.chp_code=v_chp.chp_code
        and (sa.source=v_chp.source or (v_room.scenario_set=3 and v_room.current_round=3 and v_room.twist_revealed and v_chp.source='Base' and sa.source='Twist'));
    else
      select
        coalesce(sum(sa.bc_loss),0),
        coalesce(
          jsonb_agg(sa.card_key order by sa.seq) filter(where p.id is null),
          '[]'::jsonb
        )
      into v_missing_loss,v_missing_cards
      from bcp_private.scenario_actions sa
      left join public.bcp_web_placements p
        on p.room_id=p_room_id
       and p.round_no=v_room.current_round
       and p.site=v_chp.site
       and p.card_key=sa.card_key
       and p.removed_at is null
      where sa.scenario_set=v_room.scenario_set
        and sa.round_no=v_room.current_round
        and sa.site=v_chp.site
        and sa.chp_code=v_chp.chp_code
        and (sa.source=v_chp.source or (v_room.scenario_set=3 and v_room.current_round=3 and v_room.twist_revealed and v_chp.source='Base' and sa.source='Twist'))
        and p.id is null;

      select
        coalesce(sum(x.bc_loss),0),
        coalesce(jsonb_agg(x.card_key order by x.position),'[]'::jsonb)
      into v_wasted_loss,v_wasted_cards
      from (
        select sa.card_key,sa.bc_loss,p.position
        from bcp_private.scenario_actions sa
        join public.bcp_web_placements p
          on p.room_id=p_room_id
         and p.round_no=v_room.current_round
         and p.site=v_chp.site
         and p.card_key=sa.card_key
         and p.removed_at is null
        where sa.scenario_set=v_room.scenario_set
          and sa.round_no=v_room.current_round
          and sa.site=v_chp.site
          and sa.chp_code=v_chp.chp_code
          and (sa.source=v_chp.source or (v_room.scenario_set=3 and v_room.current_round=3 and v_room.twist_revealed and v_chp.source='Base' and sa.source='Twist'))
          and exists(
            select 1
            from bcp_private.scenario_actions sb
            join public.bcp_web_placements pb
              on pb.room_id=p_room_id
             and pb.round_no=v_room.current_round
             and pb.site=v_chp.site
             and pb.card_key=sb.card_key
             and pb.removed_at is null
            where sb.scenario_set=sa.scenario_set
              and sb.round_no=sa.round_no
              and sb.site=sa.site
              and sb.chp_code=sa.chp_code
              and sb.source=sa.source
              and sb.card_key<>sa.card_key
              and (
                (sa.seq<sb.seq and p.position>pb.position)
                or (sa.seq>sb.seq and p.position<pb.position)
              )
          )
      ) x;

      v_chp_loss:=least(
        v_chp.full_failure_loss,
        coalesce(v_missing_loss,0)+coalesce(v_wasted_loss,0)
      );
    end if;

    v_round_loss:=v_round_loss+coalesce(v_chp_loss,0);

    v_expected_details:=v_expected_details || jsonb_build_array(jsonb_build_object(
      'site',v_chp.site,
      'chp_code',v_chp.chp_code,
      'actual_level',v_chp.actual_level,
      'source',v_chp.source,
      'response_cards',v_active_count,
      'expected_cards',v_expected_count,
      'missing_loss',v_missing_loss,
      'wasted_loss',v_wasted_loss,
      'chp_loss',v_chp_loss,
      'missing_cards',v_missing_cards,
      'wasted_cards',v_wasted_cards
    ));
  end loop;

  v_round_loss:=least(30,v_round_loss);

  -- Only cards still placed at lock become a real expense.
  v_cash_used:=bcp_private.web_reserved_cash(p_room_id,v_room.current_round);
  if v_cash_used>v_room.cash_remaining then raise exception 'CASH_RESERVATION_EXCEEDS_BALANCE'; end if;
  v_cash_after:=v_room.cash_remaining-v_cash_used;
  update public.bcp_web_rooms
  set cash_remaining=v_cash_after,updated_at=now()
  where id=p_room_id returning * into v_room;

  select coalesce(jsonb_agg(jsonb_build_object(
    'site',x.site,
    'chp_code',x.chp_code,
    'cards_played',x.cards_played,
    'cash_spent',x.cash_spent
  ) order by x.site,x.chp_code),'[]'::jsonb)
  into v_extra_chps
  from (
    select
      p.site,
      a.chp_code,
      count(*)::integer as cards_played,
      sum(p.cash_cost)::bigint as cash_spent
    from public.bcp_web_placements p
    join bcp_private.action_master a on a.card_key=p.card_key
    where p.room_id=p_room_id
      and p.round_no=v_room.current_round
      and p.removed_at is null
      and not exists(
        select 1
        from bcp_private.scenario_chps s
        where s.scenario_set=v_room.scenario_set
          and s.round_no=v_room.current_round
          and s.site=p.site
          and s.chp_code=a.chp_code
          and (
            s.source='Base'
            or (v_room.twist_revealed and s.source in ('Twist','Base + Twist Upgrade'))
          )
      )
    group by p.site,a.chp_code
  ) x;

  v_bc_after:=greatest(0,v_room.business_continuity-v_round_loss);

  v_outcome:=case
    when v_bc_after<=0 then 'Business Continuity เหลือ 0 — ภารกิจล้มเหลว'
    when v_round_loss<=5 then 'ควบคุมสถานการณ์ได้ดี'
    when v_round_loss<=12 then 'ควบคุมได้ แต่มีช่องว่างในการตอบสนอง'
    when v_round_loss<=20 then 'สถานการณ์ได้รับผลกระทบอย่างมีนัยสำคัญ'
    else 'ความต่อเนื่องทางธุรกิจอยู่ภายใต้แรงกดดันสูง'
  end;

  insert into public.bcp_web_round_results(
    room_id,round_no,bc_loss,bc_after,cash_used_round,cash_after,outcome
  )
  values(
    p_room_id,v_room.current_round,v_round_loss,v_bc_after,
    v_cash_used,v_cash_after,v_outcome
  )
  returning * into v_result;

  v_details:=jsonb_build_object(
    'scenario_set',v_room.scenario_set,
    'round_no',v_room.current_round,
    'expected_chps',v_expected_details,
    'extra_chps',v_extra_chps,
    'level_selection_model','implicit_from_action_choice',
    'round_cap',30
  );

  insert into bcp_private.web_round_scoring_details(room_id,round_no,details)
  values(p_room_id,v_room.current_round,v_details)
  on conflict(room_id,round_no)
  do update set details=excluded.details;

  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'round_locked',p_actor_member_id,
    jsonb_build_object(
      'bc_loss',v_round_loss,
      'bc_after',v_bc_after,
      'cash_used',v_cash_used,
      'cash_after',v_cash_after,
      'outcome',v_outcome,
      'lock_mode',case when p_require_ready then 'team_ready' else 'timeout' end,
      'play_model','private_chp_decks'
    )
  );

  if v_room.current_round>=4 or v_bc_after<=0 or v_room.admin_force_finish_pending then
    update public.bcp_web_rooms
    set status='completed',
        completed_at=now(),
        admin_force_finish_pending=false,
        business_continuity=v_bc_after,
        round_started_at=null,
        round_ends_at=null,
        twist_reveal_at=null,
        updated_at=now()
    where id=p_room_id
    returning * into v_room;

    perform bcp_private.web_reset_ready(p_room_id);
  else
    v_next_round:=v_room.current_round+1;

    update public.bcp_web_rooms
    set current_round=v_next_round,
        business_continuity=v_bc_after,
        round_started_at=now(),
        round_ends_at=now()+make_interval(secs=>timer_seconds),
        twist_reveal_at=now()+make_interval(secs=>timer_seconds-twist_at_remaining),
        twist_revealed=false,
        updated_at=now()
    where id=p_room_id
    returning * into v_room;

    perform bcp_private.web_reset_ready(p_room_id);
    perform bcp_private.web_log_event(
      p_room_id,v_next_round,'round_started',p_actor_member_id,'{}'::jsonb
    );
  end if;

  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'result',jsonb_build_object(
      'round_no',v_result.round_no,
      'bc_loss',v_result.bc_loss,
      'bc_after',v_result.bc_after,
      'cash_used_round',v_result.cash_used_round,
      'cash_after',v_result.cash_after,
      'outcome',v_result.outcome,
      'locked_at',v_result.locked_at
    ),
    'room',jsonb_build_object(
      'status',v_room.status,
      'current_round',v_room.current_round,
      'business_continuity',v_room.business_continuity,
      'cash_remaining',v_room.cash_remaining,
      'twist_revealed',v_room.twist_revealed,
      'round_started_at',v_room.round_started_at,
      'round_ends_at',v_room.round_ends_at,
      'twist_reveal_at',v_room.twist_reveal_at
    )
  );
end $function$;

CREATE OR REPLACE FUNCTION bcp_private.web_role_base(p_role text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
  select case
    when p_role='CMC' then 'CMC'
    when p_role like 'CMD_%' then 'CMD'
    when p_role like 'CMT_%' then 'CMT'
    else null
  end
$function$;

CREATE OR REPLACE FUNCTION public.bcp_web_add_deck(p_room_id uuid, p_session_token text, p_site text, p_chp_code text, p_level smallint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_site text;
  v_deck public.bcp_web_decks;
  v_order integer;
begin
  select * into v_member
  from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null or v_member.role_key is null then raise exception 'ROLE_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  v_site:=bcp_private.web_role_site(v_member.role_key);
  if v_site is null or v_site<>p_site then raise exception 'SITE_ROLE_REQUIRED'; end if;
  if p_site not in ('HO','PPD','NKL')
     or p_level not between 1 and 3
     or p_chp_code !~ '^CHP-([1-9]|1[0-4])$' then
    raise exception 'INVALID_DECK';
  end if;

  select coalesce(max(deck_order),0)+1 into v_order
  from public.bcp_web_decks
  where room_id=p_room_id and round_no=v_room.current_round and site=p_site;

  insert into public.bcp_web_decks(
    room_id,round_no,site,chp_code,selected_level,deck_order,created_by_member_id
  )
  values(
    p_room_id,v_room.current_round,p_site,p_chp_code,p_level,v_order,v_member.id
  )
  on conflict(room_id,round_no,site,chp_code) do update
    set selected_level=excluded.selected_level,updated_at=now()
  returning * into v_deck;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'deck_set',v_member.id,
    jsonb_build_object('deck_id',v_deck.id,'site',p_site,'chp_code',p_chp_code,'level',p_level)
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_deck.id,'site',v_deck.site,'chp_code',v_deck.chp_code,
    'selected_level',v_deck.selected_level,'deck_order',v_deck.deck_order
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_assign_role(p_room_id uuid, p_session_token text, p_member_id uuid, p_role_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare v_room public.bcp_web_rooms;v_member public.bcp_web_members;v_actor uuid;
begin
 if not bcp_private.web_is_admin(p_room_id,p_session_token) then raise exception 'ADMIN_REQUIRED';end if;
 if p_role_key is not null and p_role_key not in ('CMC','CMD_HO','CMD_PPD','CMD_NKL','CMT_HO','CMT_PPD','CMT_NKL')
 then raise exception 'INVALID_ROLE';end if;

 select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
 if v_room.id is null then raise exception 'ROOM_NOT_FOUND';end if;
 if v_room.status<>'lobby' then raise exception 'ROLE_ASSIGNMENT_LOCKED';end if;

 select * into v_member from public.bcp_web_members where id=p_member_id and room_id=p_room_id and left_at is null for update;
 if v_member.id is null then raise exception 'MEMBER_NOT_FOUND';end if;
 if p_role_key is null then
   update public.bcp_web_members
   set role_key=null,pending_role_key=null,role_accepted_at=null,ready_to_lock=false,updated_at=now()
   where id=v_member.id returning * into v_member;
 elsif v_member.role_key=p_role_key and v_member.pending_role_key is null then
   return jsonb_build_object('id',v_member.id,'role_key',v_member.role_key,'status','accepted','already',true);
 else
   -- Reassignment revokes any old accepted holder so only a confirmation gives the role.
   update public.bcp_web_members
   set role_key=null,role_accepted_at=null,ready_to_lock=false,updated_at=now()
   where room_id=p_room_id and role_key=p_role_key and left_at is null and id<>p_member_id;
   update public.bcp_web_members
   set pending_role_key=null,updated_at=now()
   where room_id=p_room_id and pending_role_key=p_role_key and left_at is null and id<>p_member_id;
   update public.bcp_web_members
   set role_key=case when is_bot then p_role_key else null end,
       pending_role_key=case when is_bot then null else p_role_key end,
       role_accepted_at=case when is_bot then now() else null end,
       ready_to_lock=false,updated_at=now()
   where id=v_member.id returning * into v_member;
 end if;
 v_actor:=bcp_private.web_member_id(p_room_id,p_session_token);
 perform bcp_private.web_log_event(p_room_id,null,'role_invited',v_actor,
   jsonb_build_object('member_id',v_member.id,'role_key',p_role_key,'accepted',v_member.role_key is not null));
 perform bcp_private.web_touch(p_room_id);
 return jsonb_build_object('id',v_member.id,'role_key',v_member.role_key,
   'pending_role_key',v_member.pending_role_key,
   'status',case when v_member.pending_role_key is not null then 'waiting_confirmation'
                 when v_member.role_key is not null then 'accepted' else 'cleared' end);
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_enable_solo_test(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_actor uuid;
  v_role text;
  v_token text;
  v_hash text;
  v_member public.bcp_web_members;
  v_sessions jsonb := '[]'::jsonb;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select * into v_room
  from public.bcp_web_rooms
  where id=p_room_id
  for update;

  if v_room.id is null then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.status<>'lobby' then raise exception 'SOLO_TEST_ONLY_IN_LOBBY'; end if;

  if exists(
    select 1
    from public.bcp_web_members
    where room_id=p_room_id
      and (role_key is not null or pending_role_key is not null)
      and left_at is null
  ) then
    raise exception 'CLEAR_ROLE_ASSIGNMENTS_BEFORE_SOLO_TEST';
  end if;

  delete from public.bcp_web_members
  where room_id=p_room_id
    and is_bot
    and left_at is null;

  update public.bcp_web_rooms
  set is_test_mode=true,updated_at=now()
  where id=p_room_id;

  foreach v_role in array array[
    'CMC','CMD_HO','CMD_PPD','CMD_NKL',
    'CMT_HO','CMT_PPD','CMT_NKL'
  ]
  loop
    v_token:=bcp_private.web_new_token();
    v_hash:=bcp_private.web_token_hash(v_token);

    insert into public.bcp_web_members(
      room_id,session_token_hash,display_name,role_key,is_admin,is_bot
    )
    values(
      p_room_id,
      v_hash,
      'Test · ' || v_role,
      v_role,
      false,
      true
    )
    returning * into v_member;

    v_sessions:=v_sessions || jsonb_build_array(
      jsonb_build_object(
        'member_id',v_member.id,
        'role_key',v_member.role_key,
        'display_name',v_member.display_name,
        'session_token',v_token
      )
    );
  end loop;

  v_actor:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,null,'solo_test_enabled',v_actor,jsonb_build_object('roles',7)
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'room_id',p_room_id,
    'is_test_mode',true,
    'sessions',v_sessions
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_get_state(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_base text;
  v_site text;
  v_story jsonb:='{}'::jsonb;
  v_hand jsonb:='[]'::jsonb;
  v_reserved_cash bigint:=0;
begin
  select * into v_member
  from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);

  if v_member.id is null then raise exception 'MEMBER_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id;
  if v_room.id is null then raise exception 'ROOM_NOT_FOUND'; end if;

  update public.bcp_web_members
  set last_seen_at=now()
  where id=v_member.id;

  if v_room.status='playing' then
    v_reserved_cash:=bcp_private.web_reserved_cash(p_room_id,v_room.current_round);
  end if;

  if v_room.status in ('playing','completed')
     and v_room.scenario_set is not null
     and v_room.current_round>0 then
    v_base:=bcp_private.web_role_base(v_member.role_key);
    v_site:=bcp_private.web_role_site(v_member.role_key);

    select jsonb_strip_nulls(jsonb_build_object(
      'big_story',sr.big_story,
      'site_story',case
        when v_base<>'CMT' or v_site is null then null
        else bcp_private.web_sanitize_story(ss.base_story)
      end,
      'twist_active',v_room.twist_revealed,
      'twist_story',case
        when v_room.twist_revealed then sr.twist_story
        else null
      end,
      'site_twist_story',case
        when v_room.twist_revealed and v_base='CMT' and v_site is not null
        then bcp_private.web_sanitize_story(ss.twist_story)
        else null
      end
    ))
    into v_story
    from bcp_private.scenario_rounds sr
    left join bcp_private.scenario_sites ss
      on ss.scenario_set=sr.scenario_set
     and ss.round_no=sr.round_no
     and ss.site=v_site
    where sr.scenario_set=v_room.scenario_set
      and sr.round_no=v_room.current_round;

    if v_room.scenario_set=3 and v_room.current_round=3 and v_base='CMT' and v_site='PPD' then
      if exists (
        select 1 from public.bcp_web_placements p
        where p.room_id=p_room_id and p.round_no=2 and p.site='NKL'
          and p.card_key='Factory:CHP-2:12' and p.removed_at is null
      ) then
        v_story:=jsonb_set(v_story,'{site_story}',to_jsonb(coalesce(v_story->>'site_story','') || E'\n\n' ||
          'ผลต่อเนื่องจาก Round 2: เมื่อเปิดบันทึกการผลิตเดือนก่อน ฝ่ายคลังพระประแดงพบว่างานที่รับมาผลิตแทนนครหลวงทำให้วัตถุดิบกลุ่มเดียวกันถูกใช้เร็วกว่าที่ประเมินไว้ จึงเหลือรองรับแผนใหม่เพียงประมาณ 2 วัน'));
      else
        v_story:=jsonb_set(v_story,'{site_story}',to_jsonb(coalesce(v_story->>'site_story','') || E'\n\n' ||
          'ผลต่อเนื่องจาก Round 2: เมื่อเปิดยอดคำสั่งซื้อค้างส่ง ฝ่ายวางแผนพบว่านครหลวงยังมีสินค้าที่ผลิตไม่ทันจากช่วงขาดกำลังคน ส่วนพระประแดงใช้วัตถุดิบตามภาระงานเดิม แต่ทั้งสองโรงงานยังต้องเผชิญเรือวัตถุดิบล่าช้า'));
      end if;
    end if;
    if v_member.role_key is not null and v_room.status='playing' then
      select coalesce(jsonb_agg(jsonb_build_object(
        'card_key',a.card_key,
        'chp_code',a.chp_code,
        'title',a.action_title,
        'detail',a.detail,
        'role',a.owner_label,
        'cash_cost',a.cash_cost
      ) order by a.chp_code,a.action_no),'[]'::jsonb)
      into v_hand
      from bcp_private.action_master a
      where (
        v_base=any(a.allowed_roles)
        or (v_base='CMT' and 'LRTs'=any(a.allowed_roles))
      )
      and (
        v_base='CMC'
        or a.site_type=(case when v_site='HO' then 'HO' else 'Factory' end)
      );
    end if;
  end if;

  return jsonb_build_object(
    'server_now',now(),
    'room',jsonb_build_object(
      'id',v_room.id,
      'code',v_room.code,
      'title',v_room.title,
      'status',v_room.status,
      'scenario_set',v_room.scenario_set,
      'current_round',v_room.current_round,
      'business_continuity',v_room.business_continuity,
      'starting_cash',v_room.starting_cash,
      'cash_remaining',v_room.cash_remaining,
      'cash_committed',v_room.cash_remaining,
      'cash_reserved',v_reserved_cash,
      'cash_available',v_room.cash_remaining-v_reserved_cash,
      'timer_seconds',v_room.timer_seconds,
      'twist_at_remaining',v_room.twist_at_remaining,
      'round_started_at',v_room.round_started_at,
      'round_ends_at',v_room.round_ends_at,
      'twist_reveal_at',v_room.twist_reveal_at,
      'twist_revealed',v_room.twist_revealed,
      'paused_at',v_room.paused_at,
      'pause_round_remaining_seconds',v_room.pause_round_remaining_seconds,
      'late_join_until',v_room.late_join_until,
      'completed_at',v_room.completed_at,
      'closed_at',v_room.closed_at,
      'close_reason',v_room.close_reason,
      'is_test_mode',v_room.is_test_mode,
      'revision',v_room.revision
    ),
    'me',jsonb_build_object(
      'id',v_member.id,
      'display_name',v_member.display_name,
      'role_key',v_member.role_key,
      'pending_role_key',v_member.pending_role_key,
      'pending_guide',(select jsonb_build_object('title',g.title,'summary',g.summary,'points',g.sections,'source',g.source)
         from bcp_private.web_training_guides g
         where g.guide_key=split_part(v_member.pending_role_key,'_',1)),
      'is_admin',v_member.is_admin,
      'is_bot',v_member.is_bot,
      'ready_to_lock',v_member.ready_to_lock
    ),
    'story',v_story,
    'hand',v_hand,
    'members',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',m.id,
        'display_name',m.display_name,
        'role_key',m.role_key,
        'pending_role_key',case when v_member.is_admin then m.pending_role_key else null end,
        'role_accepted_at',case when v_member.is_admin then m.role_accepted_at else null end,
        'is_admin',m.is_admin,
        'is_bot',m.is_bot,
        'ready_to_lock',m.ready_to_lock,
        'joined_at',m.joined_at,
        'last_seen_at',m.last_seen_at,
        'online',case
          when m.is_bot then true
          else m.last_seen_at > now()-interval '45 seconds'
        end
      ) order by m.joined_at),'[]'::jsonb)
      from public.bcp_web_members m
      where m.room_id=p_room_id
        and m.left_at is null
    ),
    'decks',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',d.id,
        'room_id',d.room_id,
        'round_no',d.round_no,
        'site',d.site,
        'chp_code',d.chp_code,
        'selected_level',d.selected_level,
        'deck_order',d.deck_order,
        'created_by_member_id',d.created_by_member_id
      ) order by d.site,d.deck_order),'[]'::jsonb)
      from public.bcp_web_decks d
      where d.room_id=p_room_id
        and d.round_no=v_room.current_round
        and (v_site is null or d.site=v_site)
    ),
    'placements',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',p.id,
        'room_id',p.room_id,
        'round_no',p.round_no,
        'site',p.site,
        'deck_id',p.deck_id,
        'card_key',p.card_key,
        'placed_by_member_id',p.placed_by_member_id,
        'position',p.position,
        'cash_cost',p.cash_cost,
        'placed_at',p.placed_at,
        'chp_code',a.chp_code,
        'title',a.action_title,
        'detail',a.detail,
        'role',a.owner_label
      ) order by p.site,p.deck_id,p.position),'[]'::jsonb)
      from public.bcp_web_placements p
      join bcp_private.action_master a on a.card_key=p.card_key
      where p.room_id=p_room_id
        and p.round_no=v_room.current_round
        and p.removed_at is null
        and (v_site is null or p.site=v_site)
    ),
    'round_results',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'round_no',rr.round_no,
        'bc_loss',rr.bc_loss,
        'bc_after',rr.bc_after,
        'cash_used_round',rr.cash_used_round,
        'cash_after',rr.cash_after,
        'outcome',rr.outcome,
        'locked_at',rr.locked_at
      ) order by rr.round_no),'[]'::jsonb)
      from public.bcp_web_round_results rr
      where rr.room_id=p_room_id
    )
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_play_action(p_room_id uuid, p_session_token text, p_deck_id uuid, p_card_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_deck public.bcp_web_decks;
  v_card bcp_private.action_master;
  v_base text;
  v_member_site text;
  v_existing public.bcp_web_placements;
  v_pos integer;
  v_placement public.bcp_web_placements;
begin
  select * into v_member from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null or v_member.role_key is null then raise exception 'ROLE_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  select * into v_deck from public.bcp_web_decks
  where id=p_deck_id and room_id=p_room_id and round_no=v_room.current_round;
  if v_deck.id is null then raise exception 'DECK_NOT_FOUND'; end if;

  select * into v_card from bcp_private.action_master where card_key=p_card_key;
  if v_card.card_key is null then raise exception 'CARD_NOT_FOUND'; end if;

  v_base:=bcp_private.web_role_base(v_member.role_key);
  v_member_site:=bcp_private.web_role_site(v_member.role_key);

  if not (
    v_base=any(v_card.allowed_roles)
    or (v_base='CMT' and 'LRTs'=any(v_card.allowed_roles))
  ) then
    raise exception 'CARD_NOT_OWNED_BY_ROLE';
  end if;

  if v_base<>'CMC' and v_member_site<>v_deck.site then raise exception 'WRONG_SITE'; end if;
  if v_card.site_type<>(case when v_deck.site='HO' then 'HO' else 'Factory' end) then
    raise exception 'CARD_SITE_TYPE_MISMATCH';
  end if;

  select * into v_existing
  from public.bcp_web_placements
  where room_id=p_room_id and round_no=v_room.current_round
    and site=v_deck.site and card_key=p_card_key
  limit 1;

  if v_existing.id is not null and v_existing.removed_at is null then
    raise exception 'CARD_ALREADY_USED';
  end if;

  select coalesce(max(position),0)+1 into v_pos
  from public.bcp_web_placements
  where deck_id=p_deck_id and removed_at is null;

  -- A placement reserves spendable cash; committed cash changes only when the round locks.
  if v_room.cash_remaining-bcp_private.web_reserved_cash(p_room_id,v_room.current_round)<v_card.cash_cost then
    raise exception 'INSUFFICIENT_CASH';
  end if;

  if v_existing.id is null then
    insert into public.bcp_web_placements(
      room_id,round_no,site,deck_id,card_key,placed_by_member_id,position,cash_cost
    )
    values(
      p_room_id,v_room.current_round,v_deck.site,p_deck_id,p_card_key,v_member.id,v_pos,v_card.cash_cost
    )
    returning * into v_placement;
  else
    update public.bcp_web_placements
    set deck_id=p_deck_id,placed_by_member_id=v_member.id,position=v_pos,
        removed_at=null,updated_at=now()
    where id=v_existing.id
    returning * into v_placement;
  end if;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'action_played',v_member.id,
    jsonb_build_object(
      'placement_id',v_placement.id,'deck_id',p_deck_id,'site',v_deck.site,
      'card_key',p_card_key,'cash_cost',v_card.cash_cost
    )
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_placement.id,'deck_id',v_placement.deck_id,'card_key',v_placement.card_key,
    'site',v_placement.site,'position',v_placement.position,'cash_cost',v_placement.cash_cost
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_play_action_direct(p_room_id uuid, p_session_token text, p_site text, p_card_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_card bcp_private.action_master;
  v_base text;
  v_member_site text;
  v_expected_site_type text;
  v_deck public.bcp_web_decks;
  v_existing public.bcp_web_placements;
  v_pos integer;
  v_order integer;
  v_placement public.bcp_web_placements;
begin
  select * into v_member
  from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);

  if v_member.id is null or v_member.role_key is null then
    raise exception 'ROLE_REQUIRED';
  end if;

  select * into v_room
  from public.bcp_web_rooms
  where id=p_room_id
  for update;

  if v_room.id is null or v_room.status<>'playing' then
    raise exception 'GAME_NOT_PLAYING';
  end if;
  if v_room.paused_at is not null then
    raise exception 'GAME_PAUSED';
  end if;
  if p_site not in ('HO','PPD','NKL') then
    raise exception 'INVALID_SITE';
  end if;

  select * into v_card
  from bcp_private.action_master
  where card_key=p_card_key;

  if v_card.card_key is null then
    raise exception 'CARD_NOT_FOUND';
  end if;

  v_base:=bcp_private.web_role_base(v_member.role_key);
  v_member_site:=bcp_private.web_role_site(v_member.role_key);
  v_expected_site_type:=case when p_site='HO' then 'HO' else 'Factory' end;

  if not (
    v_base=any(v_card.allowed_roles)
    or (v_base='CMT' and 'LRTs'=any(v_card.allowed_roles))
  ) then
    raise exception 'CARD_NOT_OWNED_BY_ROLE';
  end if;

  if v_base<>'CMC' and v_member_site<>p_site then
    raise exception 'WRONG_SITE';
  end if;

  if v_card.site_type<>v_expected_site_type then
    raise exception 'CARD_SITE_TYPE_MISMATCH';
  end if;

  select * into v_existing
  from public.bcp_web_placements
  where room_id=p_room_id
    and round_no=v_room.current_round
    and site=p_site
    and card_key=p_card_key
  limit 1;

  if v_existing.id is not null and v_existing.removed_at is null then
    raise exception 'CARD_ALREADY_USED';
  end if;

  select * into v_deck
  from public.bcp_web_decks
  where room_id=p_room_id
    and round_no=v_room.current_round
    and site=p_site
    and chp_code=v_card.chp_code
  limit 1
  for update;

  if v_deck.id is null then
    select coalesce(max(deck_order),0)+1 into v_order
    from public.bcp_web_decks
    where room_id=p_room_id
      and round_no=v_room.current_round
      and site=p_site;

    insert into public.bcp_web_decks(
      room_id,round_no,site,chp_code,selected_level,deck_order,created_by_member_id
    )
    values(
      p_room_id,v_room.current_round,p_site,v_card.chp_code,null,v_order,v_member.id
    )
    returning * into v_deck;
  end if;

  select coalesce(max(position),0)+1 into v_pos
  from public.bcp_web_placements
  where deck_id=v_deck.id
    and removed_at is null;

  -- A placement reserves spendable cash; committed cash changes only when the round locks.
  if v_room.cash_remaining-bcp_private.web_reserved_cash(p_room_id,v_room.current_round)<v_card.cash_cost then
    raise exception 'INSUFFICIENT_CASH';
  end if;

  if v_existing.id is null then
    insert into public.bcp_web_placements(
      room_id,round_no,site,deck_id,card_key,placed_by_member_id,position,cash_cost
    )
    values(
      p_room_id,v_room.current_round,p_site,v_deck.id,p_card_key,v_member.id,v_pos,v_card.cash_cost
    )
    returning * into v_placement;
  else
    update public.bcp_web_placements
    set deck_id=v_deck.id,
        placed_by_member_id=v_member.id,
        position=v_pos,
        removed_at=null,
        updated_at=now()
    where id=v_existing.id
    returning * into v_placement;
  end if;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'action_played',v_member.id,
    jsonb_build_object(
      'placement_id',v_placement.id,
      'site',p_site,
      'chp_code',v_card.chp_code,
      'card_key',p_card_key,
      'cash_cost',v_card.cash_cost,
      'play_model','private_chp_deck_direct'
    )
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_placement.id,
    'deck_id',v_placement.deck_id,
    'card_key',v_placement.card_key,
    'site',v_placement.site,
    'chp_code',v_card.chp_code,
    'position',v_placement.position,
    'cash_cost',v_placement.cash_cost
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_reassign_role(p_room_id uuid, p_session_token text, p_member_id uuid, p_role_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_target public.bcp_web_members;
  v_holder public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_actor uuid;
  v_transferred integer:=0;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_role_key not in ('CMC','CMD_HO','CMD_PPD','CMD_NKL','CMT_HO','CMT_PPD','CMT_NKL') then
    raise exception 'INVALID_ROLE';
  end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;

  select * into v_target
  from public.bcp_web_members
  where id=p_member_id and room_id=p_room_id and left_at is null
  for update;

  if v_target.id is null then raise exception 'MEMBER_NOT_FOUND'; end if;
  if v_target.is_bot then raise exception 'BOT_ROLE_RECOVERY_NOT_ALLOWED'; end if;
  if v_target.role_key is not null and v_target.role_key<>p_role_key then
    raise exception 'TARGET_ALREADY_HAS_ROLE';
  end if;

  select * into v_holder
  from public.bcp_web_members
  where room_id=p_room_id and role_key=p_role_key and left_at is null
  limit 1
  for update;

  if v_holder.id is not null
     and v_holder.id<>v_target.id
     and v_holder.last_seen_at > now()-interval '90 seconds'
     and not v_holder.is_bot then
    raise exception 'ROLE_HOLDER_STILL_ONLINE';
  end if;

  if v_holder.id is not null and v_holder.id<>v_target.id then
    update public.bcp_web_placements
    set placed_by_member_id=v_target.id,updated_at=now()
    where room_id=p_room_id
      and round_no=v_room.current_round
      and placed_by_member_id=v_holder.id
      and removed_at is null;
    get diagnostics v_transferred = row_count;

    update public.bcp_web_members
    set role_key=null,ready_to_lock=false,updated_at=now()
    where id=v_holder.id;
  end if;

  update public.bcp_web_members
  set role_key=p_role_key,ready_to_lock=false,last_seen_at=now(),updated_at=now()
  where id=v_target.id
  returning * into v_target;

  perform bcp_private.web_reset_ready(p_room_id);
  v_actor:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'role_reassigned',v_actor,
    jsonb_build_object(
      'role_key',p_role_key,
      'new_member_id',v_target.id,
      'old_member_id',v_holder.id,
      'active_cards_transferred',v_transferred
    )
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_target.id,'display_name',v_target.display_name,'role_key',v_target.role_key,
    'active_cards_transferred',v_transferred
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_remove_deck(p_room_id uuid, p_session_token text, p_deck_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_deck public.bcp_web_decks;
  v_site text;
begin
  select * into v_member from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null then raise exception 'MEMBER_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  select * into v_deck from public.bcp_web_decks
  where id=p_deck_id and room_id=p_room_id and round_no=v_room.current_round;
  if v_deck.id is null then raise exception 'DECK_NOT_FOUND'; end if;

  v_site:=bcp_private.web_role_site(v_member.role_key);
  if (v_site is not null and v_site<>v_deck.site)
    or (v_site is null and v_member.role_key<>'CMC' and not v_member.is_admin) then
    raise exception 'SITE_ROLE_REQUIRED';
  end if;

  if exists(
    select 1 from public.bcp_web_placements
    where deck_id=p_deck_id and removed_at is null
  ) then
    raise exception 'DECK_HAS_ACTIVE_CARDS';
  end if;

  delete from public.bcp_web_decks where id=p_deck_id;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'deck_removed',v_member.id,
    jsonb_build_object('deck_id',p_deck_id,'site',v_deck.site,'chp_code',v_deck.chp_code)
  );
  perform bcp_private.web_touch(p_room_id);
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_reorder_deck(p_room_id uuid, p_session_token text, p_deck_id uuid, p_placement_ids uuid[])
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_expected integer;
  v_given integer;
begin
  select * into v_member from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null or v_member.role_key is null then raise exception 'ROLE_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  if not exists(
    select 1 from public.bcp_web_decks
    where id=p_deck_id and room_id=p_room_id and round_no=v_room.current_round
  ) then raise exception 'DECK_NOT_FOUND'; end if;

  -- Only an assigned Site's CMD/CMT may reorder that Site's Actions.
  -- CMC is the team-wide coordinator and may reorder any Site.
  if v_member.role_key<>'CMC' and not exists (
    select 1 from public.bcp_web_decks d
    where d.id=p_deck_id and d.site=bcp_private.web_role_site(v_member.role_key)
  ) then raise exception 'SITE_ROLE_REQUIRED'; end if;

  select count(*) into v_expected
  from public.bcp_web_placements
  where deck_id=p_deck_id and removed_at is null;

  select count(distinct x) into v_given
  from unnest(coalesce(p_placement_ids,'{}'::uuid[])) x;

  if v_expected<>v_given or exists(
    select 1
    from unnest(coalesce(p_placement_ids,'{}'::uuid[])) x
    where not exists(
      select 1 from public.bcp_web_placements p
      where p.id=x and p.deck_id=p_deck_id and p.removed_at is null
    )
  ) then
    raise exception 'ORDER_MUST_INCLUDE_ALL_ACTIVE_CARDS_ONCE';
  end if;

  with ord as (
    select x as id,ordinality::int as pos
    from unnest(coalesce(p_placement_ids,'{}'::uuid[]))
         with ordinality as u(x,ordinality)
  )
  update public.bcp_web_placements p
  set position=ord.pos,updated_at=now()
  from ord
  where p.id=ord.id;

  perform bcp_private.web_reset_ready(p_room_id);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'deck_reordered',v_member.id,
    jsonb_build_object('deck_id',p_deck_id,'placement_ids',to_jsonb(p_placement_ids))
  );
  perform bcp_private.web_touch(p_room_id);
  return true;
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_set_ready(p_room_id uuid, p_session_token text, p_ready boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member public.bcp_web_members;
  v_room public.bcp_web_rooms;
  v_ready_count integer;
  v_role_count integer;
  v_has_twist boolean;
  v_auto_locked jsonb:=null;
begin
  select * into v_member from public.bcp_web_members
  where id=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member.id is null or v_member.role_key is null then raise exception 'ROLE_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  update public.bcp_web_members
  set ready_to_lock=p_ready,updated_at=now()
  where id=v_member.id
  returning * into v_member;

  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,
    case when p_ready then 'player_ready' else 'player_unready' end,
    v_member.id,jsonb_build_object('role_key',v_member.role_key)
  );
  -- Room row is locked above: concurrent Ready requests serialize here.
  -- The seventh Ready now advances on the SERVER in the same transaction.
  select count(*) filter(where role_key is not null),
         count(*) filter(where role_key is not null and ready_to_lock)
    into v_role_count,v_ready_count
    from public.bcp_web_members where room_id=p_room_id and left_at is null;
  if p_ready and v_role_count=7 and v_ready_count=7 then
    select coalesce(nullif(btrim(twist_story),''),'')<>''
      into v_has_twist from bcp_private.scenario_rounds
      where scenario_set=v_room.scenario_set and round_no=v_room.current_round;
    if not coalesce(v_has_twist,false) or v_room.twist_revealed
      or (v_room.scenario_set=3 and v_room.current_round=3) then
      v_auto_locked:=bcp_private.web_lock_round_internal(p_room_id,v_member.id,true);
    end if;
  end if;
  if v_auto_locked is null then perform bcp_private.web_touch(p_room_id); end if;
  return jsonb_build_object(
    'id',v_member.id,'role_key',v_member.role_key,'ready_to_lock',v_member.ready_to_lock,
    'ready_count',v_ready_count,'role_count',v_role_count,
    'round_locked',v_auto_locked is not null,
    'locked_round',case when v_auto_locked is not null then v_room.current_round else null end,
    'waiting_for_twist',p_ready and v_ready_count=7 and coalesce(v_has_twist,false)
      and not v_room.twist_revealed and not (v_room.scenario_set=3 and v_room.current_round=3)
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_start_game(p_room_id uuid, p_session_token text, p_scenario_set smallint, p_starting_cash bigint, p_timer_seconds integer DEFAULT 900, p_twist_at_remaining integer DEFAULT 360)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_roles integer;
  v_available_roles integer;
  v_actor uuid;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then raise exception 'ADMIN_REQUIRED'; end if;
  if p_scenario_set not in (1,2,3) then raise exception 'INVALID_SCENARIO_SET'; end if;
  if p_starting_cash is null or p_starting_cash<=0 then raise exception 'INVALID_STARTING_CASH'; end if;
  if p_timer_seconds not between 60 and 3600 then raise exception 'INVALID_TIMER'; end if;
  if p_twist_at_remaining<0 or p_twist_at_remaining>=p_timer_seconds then raise exception 'INVALID_TWIST_TIMING'; end if;

  select count(*) into v_roles
  from public.bcp_web_members
  where room_id=p_room_id
    and role_key is not null
    and left_at is null;

  if v_roles<>7 then raise exception 'ALL_7_ROLES_REQUIRED'; end if;

  select count(*) into v_available_roles
  from public.bcp_web_members
  where room_id=p_room_id
    and role_key is not null
    and left_at is null
    and (is_bot or last_seen_at > now()-interval '90 seconds');

  if v_available_roles<>7 then raise exception 'ALL_7_ROLES_MUST_BE_ONLINE'; end if;

  update public.bcp_web_rooms
  set status='playing',
      scenario_set=p_scenario_set,
      current_round=1,
      business_continuity=100,
      starting_cash=p_starting_cash,
      cash_remaining=p_starting_cash,
      timer_seconds=p_timer_seconds,
      twist_at_remaining=p_twist_at_remaining,
      round_started_at=now(),
      round_ends_at=now()+make_interval(secs=>p_timer_seconds),
      twist_reveal_at=now()+make_interval(secs=>p_timer_seconds-p_twist_at_remaining),
      twist_revealed=false,
      late_join_until=null,
      paused_at=null,
      pause_round_remaining_seconds=null,
      pause_twist_remaining_seconds=null,
      updated_at=now()
  where id=p_room_id and status='lobby'
  returning * into v_room;

  if v_room.id is null then raise exception 'ROOM_NOT_IN_LOBBY'; end if;

  perform bcp_private.web_reset_ready(p_room_id);
  v_actor:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,1::smallint,'game_started',v_actor,
    jsonb_build_object(
      'scenario_set',p_scenario_set,
      'starting_cash',p_starting_cash,
      'timer_seconds',p_timer_seconds,
      'twist_at_remaining',p_twist_at_remaining
    )
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object(
    'id',v_room.id,'code',v_room.code,'status',v_room.status,
    'scenario_set',v_room.scenario_set,'current_round',v_room.current_round,
    'business_continuity',v_room.business_continuity,
    'starting_cash',v_room.starting_cash,'cash_remaining',v_room.cash_remaining,
    'timer_seconds',v_room.timer_seconds,'twist_at_remaining',v_room.twist_at_remaining,
    'round_started_at',v_room.round_started_at,'round_ends_at',v_room.round_ends_at,
    'twist_reveal_at',v_room.twist_reveal_at,'twist_revealed',v_room.twist_revealed
  );
end $function$;
CREATE OR REPLACE FUNCTION public.bcp_web_get_debrief(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_member_id uuid;
  v_room public.bcp_web_rooms;
begin
  v_member_id:=bcp_private.web_member_id(p_room_id,p_session_token);
  if v_member_id is null then raise exception 'MEMBER_REQUIRED'; end if;

  select * into v_room from public.bcp_web_rooms where id=p_room_id;
  if v_room.id is null then raise exception 'ROOM_NOT_FOUND'; end if;
  if v_room.status<>'completed' then raise exception 'DEBRIEF_AVAILABLE_AFTER_ROUND_4'; end if;

  return jsonb_build_object(
    'room',jsonb_build_object(
      'id',v_room.id,'code',v_room.code,'title',v_room.title,
      'business_continuity',v_room.business_continuity,
      'starting_cash',v_room.starting_cash,'cash_remaining',v_room.cash_remaining
    ),
    'rounds',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'round_no',rr.round_no,
        'summary',jsonb_build_object(
          'bc_loss',rr.bc_loss,'bc_after',rr.bc_after,
          'cash_used_round',rr.cash_used_round,'cash_after',rr.cash_after,
          'outcome',rr.outcome,'locked_at',rr.locked_at
        ),
        'scoring',sd.details
      ) order by rr.round_no),'[]'::jsonb)
      from public.bcp_web_round_results rr
      left join bcp_private.web_round_scoring_details sd
        on sd.room_id=rr.room_id and sd.round_no=rr.round_no
      where rr.room_id=p_room_id
    ),
    'answer_key',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'round_no',sa.round_no,'site',sa.site,'chp_code',sa.chp_code,
        'level',sa.actual_level,'source',case when v_room.scenario_set=3 and sa.round_no=3 and sa.site='PPD' and sa.source='Twist' then 'Base' else sa.source end,'seq',sa.seq,
        'card_key',sa.card_key,'title',am.action_title,'detail',am.detail,
        'role',am.owner_label,'cash_cost',am.cash_cost,'bc_loss',sa.bc_loss
      ) order by sa.round_no,sa.site,sa.chp_code,sa.seq),'[]'::jsonb)
      from bcp_private.scenario_actions sa
      join bcp_private.action_master am on am.card_key=sa.card_key
      where sa.scenario_set=v_room.scenario_set and sa.round_no<=v_room.current_round
        and (
          v_room.scenario_set<>3 or sa.round_no<>3 or sa.source<>'Twist'
          or exists (
            select 1
            from bcp_private.web_round_scoring_details d,
                 lateral jsonb_array_elements(d.details->'expected_chps') ec
            where d.room_id=p_room_id and d.round_no=3
              and ec->>'site'=sa.site and ec->>'chp_code'=sa.chp_code
              and (ec->>'expected_cards')::int >= case when sa.site='PPD' then 3 else 1 end
          )
        )
    ),
    'card_catalog',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'card_key',a.card_key,'title',a.action_title,'chp_code',a.chp_code,
        'role',a.owner_label,'cash_cost',a.cash_cost,'site_type',a.site_type
      ) order by a.chp_code,a.action_no),'[]'::jsonb)
      from bcp_private.action_master a
    ),
    'members',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',m.id,'display_name',m.display_name,'role_key',m.role_key,'is_bot',m.is_bot
      ) order by m.joined_at),'[]'::jsonb)
      from public.bcp_web_members m where m.room_id=p_room_id
    ),
    'replay',(
      select coalesce(jsonb_agg(jsonb_build_object(
        'id',e.id,'round_no',e.round_no,'event_type',e.event_type,
        'actor_member_id',e.actor_member_id,'payload',e.payload,'created_at',e.created_at
      ) order by e.created_at),'[]'::jsonb)
      from public.bcp_web_events e where e.room_id=p_room_id
    )
  );
end $function$;
DROP FUNCTION IF EXISTS public.bcp_web_record_basic_plan_v2(uuid,text,smallint,smallint,text,text,text,boolean);
-- Preserve decision history even after rolling back game code. If there are no records, the table may be removed in a separate reviewed cleanup.
ALTER TABLE bcp_private.web_basic_plan_records_v2 RENAME TO web_basic_plan_records_v2_rollback_archive;
DROP FUNCTION IF EXISTS public.bcp_web_play_macro_v2(uuid,text,text,text,text[]);
DROP FUNCTION IF EXISTS public.bcp_web_rules_version();
DROP TABLE IF EXISTS bcp_private.web_macro_map_v2;
-- Retain expanded constraints so historical V2 role keys are not invalidated. Do not delete history.

CREATE OR REPLACE FUNCTION public.bcp_web_admin_override(p_room_id uuid, p_session_token text, p_action text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_admin uuid;
  v_has_twist boolean;
  v_role_count int;
  v_ready_before int;
  v_revealed boolean:=false;
  v_finish boolean;
  v_score jsonb;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;
  if p_action not in ('reveal_twist','end_round','finish_game') then
    raise exception 'INVALID_ADMIN_ACTION';
  end if;

  select * into v_room from public.bcp_web_rooms
  where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then
    raise exception 'GAME_NOT_PLAYING';
  end if;
  v_admin:=bcp_private.web_member_id(p_room_id,p_session_token);

  select coalesce(btrim(twist_story),'')<>'' into v_has_twist
  from bcp_private.scenario_rounds
  where scenario_set=v_room.scenario_set and round_no=v_room.current_round;

  if p_action='reveal_twist' then
    if not coalesce(v_has_twist,false) then
      return jsonb_build_object('revealed',false,'reason','NO_TWIST_THIS_ROUND');
    end if;
    if v_room.twist_revealed then
      return jsonb_build_object('revealed',true,'already',true);
    end if;
    update public.bcp_web_rooms set twist_revealed=true,updated_at=now()
    where id=p_room_id;
    perform bcp_private.web_reset_ready(p_room_id);
    perform bcp_private.web_log_event(
      p_room_id,v_room.current_round,'twist_revealed',v_admin,
      jsonb_build_object('admin_override',true,'manual_early_reveal',true)
    );
    perform bcp_private.web_touch(p_room_id);
    return jsonb_build_object('revealed',true,'admin_override',true,'round_no',v_room.current_round);
  end if;

  select count(*),count(*) filter (where ready_to_lock)
  into v_role_count,v_ready_before
  from public.bcp_web_members
  where room_id=p_room_id and role_key is not null and left_at is null;
  if v_role_count<>7 then raise exception 'ALL_7_ROLES_REQUIRED'; end if;

  if coalesce(v_has_twist,false) and not v_room.twist_revealed and not (v_room.scenario_set=3 and v_room.current_round=3) then
    update public.bcp_web_rooms set twist_revealed=true,updated_at=now()
    where id=p_room_id;
    v_revealed:=true;
    perform bcp_private.web_log_event(
      p_room_id,v_room.current_round,'twist_revealed',v_admin,
      jsonb_build_object('admin_override',true,'auto_reveal_before_lock',true)
    );
  end if;

  v_finish:=(p_action='finish_game');
  update public.bcp_web_rooms set
    admin_force_finish_pending=v_finish,
    paused_at=null,
    pause_round_remaining_seconds=null,
    pause_twist_remaining_seconds=null,
    updated_at=now()
  where id=p_room_id;

  update public.bcp_web_members
  set ready_to_lock=true,updated_at=now()
  where room_id=p_room_id and role_key is not null and left_at is null;

  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'admin_override',v_admin,
    jsonb_build_object('action',p_action,'ready_before',v_ready_before,
      'ready_after',7,'twist_auto_revealed',v_revealed,'was_paused',v_room.paused_at is not null)
  );
  v_score:=bcp_private.web_lock_round_internal(p_room_id,v_admin,true);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'admin_override_completed',v_admin,
    jsonb_build_object('action',p_action,'round_no',v_room.current_round,
      'final_status',v_score->'room'->>'status')
  );
  return jsonb_build_object('all_ready',true,'ready_roles',7,
    'ready_before',v_ready_before,'locked_round',v_room.current_round,
    'twist_auto_revealed',v_revealed,'force_finished',v_finish,'result',v_score);
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_solo_all_ready_and_lock(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_admin_id uuid;
  v_role_count integer;
  v_bot_count integer;
  v_updated integer;
  v_has_twist boolean;
  v_result jsonb;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select * into v_room from public.bcp_web_rooms
  where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if not coalesce(v_room.is_test_mode,false) then raise exception 'SOLO_TEST_ONLY'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  select count(*),count(*) filter (where is_bot and left_at is null)
  into v_role_count,v_bot_count
  from public.bcp_web_members
  where room_id=p_room_id and role_key is not null and left_at is null;
  if v_role_count<>7 or v_bot_count<>7 then raise exception 'SOLO_TEST_7_VIRTUAL_ROLES_REQUIRED'; end if;

  select coalesce(btrim(twist_story),'')<>'' into v_has_twist
  from bcp_private.scenario_rounds
  where scenario_set=v_room.scenario_set and round_no=v_room.current_round;
  if coalesce(v_has_twist,false) and not v_room.twist_revealed then
    raise exception 'SOLO_REVEAL_TWIST_FIRST';
  end if;

  update public.bcp_web_members
  set ready_to_lock=true,updated_at=now()
  where room_id=p_room_id and role_key is not null and is_bot and left_at is null;
  get diagnostics v_updated=row_count;
  if v_updated<>7 then raise exception 'SOLO_TEST_7_VIRTUAL_ROLES_REQUIRED'; end if;

  v_admin_id:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'solo_all_ready',v_admin_id,
    jsonb_build_object('ready_roles',7,'mode','solo_test')
  );

  -- Calls the existing authoritative scorer with its full Ready/Twist guards.
  v_result:=bcp_private.web_lock_round_internal(p_room_id,v_admin_id,true);

  return jsonb_build_object(
    'all_ready',true,
    'ready_roles',7,
    'locked_round',v_room.current_round,
    'result',v_result
  );
end $function$;

CREATE OR REPLACE FUNCTION public.bcp_web_solo_reveal_twist_now(p_room_id uuid, p_session_token text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'bcp_private'
AS $function$
declare
  v_room public.bcp_web_rooms;
  v_member_id uuid;
  v_twist_exists boolean;
  v_bot_count integer;
  v_role_count integer;
begin
  if not bcp_private.web_is_admin(p_room_id,p_session_token) then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select * into v_room from public.bcp_web_rooms
  where id=p_room_id for update;
  if v_room.id is null or v_room.status<>'playing' then raise exception 'GAME_NOT_PLAYING'; end if;
  if not coalesce(v_room.is_test_mode,false) then raise exception 'SOLO_TEST_ONLY'; end if;
  if v_room.paused_at is not null then raise exception 'GAME_PAUSED'; end if;

  select count(*),count(*) filter (where is_bot and left_at is null)
  into v_role_count,v_bot_count
  from public.bcp_web_members
  where room_id=p_room_id and role_key is not null and left_at is null;
  if v_role_count<>7 or v_bot_count<>7 then raise exception 'SOLO_TEST_7_VIRTUAL_ROLES_REQUIRED'; end if;

  select coalesce(btrim(twist_story),'')<>'' into v_twist_exists
  from bcp_private.scenario_rounds
  where scenario_set=v_room.scenario_set and round_no=v_room.current_round;

  if not coalesce(v_twist_exists,false) then
    return jsonb_build_object('revealed',false,'reason','NO_TWIST_THIS_ROUND');
  end if;

  if v_room.twist_revealed then
    return jsonb_build_object('revealed',true,'already',true);
  end if;

  update public.bcp_web_rooms set twist_revealed=true,updated_at=now()
  where id=p_room_id;

  perform bcp_private.web_reset_ready(p_room_id);
  v_member_id:=bcp_private.web_member_id(p_room_id,p_session_token);
  perform bcp_private.web_log_event(
    p_room_id,v_room.current_round,'twist_revealed',v_member_id,
    jsonb_build_object('manual_solo_reveal',true)
  );
  perform bcp_private.web_touch(p_room_id);

  return jsonb_build_object('revealed',true,'round_no',v_room.current_round,'manual_solo_reveal',true);
end $function$;
COMMIT;
