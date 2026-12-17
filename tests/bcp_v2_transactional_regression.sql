-- Run inside BEGIN / ROLLBACK on an isolated DB. See release notes.
-- Run against a disposable/staging database after candidate migration.
-- This test is transactional. It never returns room tokens or persists simulated users.
DO $regression$
DECLARE 
 v_set int; v_round int; v_room uuid; v_admin text; v_created jsonb; v_solo jsonb; v_session jsonb;
 v_cmd text; v_cmc text; v_cmt_ho text; v_hand jsonb; v_action record; v_role text; v_token text;
 v_macro text; v_keys text[]; v_sites text[]; v_price bigint; v_before bigint; v_after bigint; v_result jsonb;
 v_expected bigint; v_count int; v_msg text;
BEGIN
 IF (SELECT count(DISTINCT macro_id) FROM bcp_private.web_macro_map_v2)<>193 THEN RAISE EXCEPTION 'TEST_MAP_COUNT'; END IF;
 IF (SELECT count(*) FROM bcp_private.web_macro_map_v2)<>287 THEN RAISE EXCEPTION 'TEST_MAP_COVERAGE'; END IF;
 FOR v_set IN 1..3 LOOP
  v_created:=public.bcp_web_create_room('Rollback-only V2 regression','QA Facilitator');
  v_room:=(v_created->'room'->>'id')::uuid; v_admin:=v_created->>'session_token';
  v_solo:=public.bcp_web_enable_solo_test(v_room,v_admin);
  IF jsonb_array_length(v_solo->'sessions')<>5 THEN RAISE EXCEPTION 'TEST_SOLO_ROLE_COUNT'; END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(v_solo->'sessions') s WHERE s->>'role_key'='CMD')<>1 THEN RAISE EXCEPTION 'TEST_SINGLE_CMD'; END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(v_solo->'sessions') s WHERE s->>'role_key'='CMC')<>1 THEN RAISE EXCEPTION 'TEST_SINGLE_GLOBAL_CMC'; END IF;
  SELECT s->>'session_token' INTO v_cmd FROM jsonb_array_elements(v_solo->'sessions') s WHERE s->>'role_key'='CMD';
  SELECT s->>'session_token' INTO v_cmc FROM jsonb_array_elements(v_solo->'sessions') s WHERE s->>'role_key'='CMC';
  SELECT s->>'session_token' INTO v_cmt_ho FROM jsonb_array_elements(v_solo->'sessions') s WHERE s->>'role_key'='CMT_HO';
  PERFORM public.bcp_web_start_game(v_room,v_admin,v_set::smallint,11000000,900,360);
  v_hand:=public.bcp_web_get_state(v_room,v_cmd);
  IF v_hand->'room'->>'rules_version'<>'basic-plan-macro-v2' THEN RAISE EXCEPTION 'TEST_VERSION'; END IF;
  IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v_hand->'hand') c WHERE c->>'card_key' LIKE 'HO:%') OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(v_hand->'hand') c WHERE c->>'card_key' LIKE 'Factory:%') THEN RAISE EXCEPTION 'TEST_CMD_CROSS_SITE_HAND'; END IF;
  IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(public.bcp_web_get_state(v_room,v_cmc)->'hand') c WHERE c->>'card_key' LIKE 'HO:%') OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(public.bcp_web_get_state(v_room,v_cmc)->'hand') c WHERE c->>'card_key' LIKE 'Factory:%') THEN RAISE EXCEPTION 'TEST_CMC_GLOBAL_HAND'; END IF;
  IF EXISTS(SELECT 1 FROM jsonb_array_elements(v_hand->'hand') c WHERE c->>'macro_id' IS NULL) THEN RAISE EXCEPTION 'TEST_MISSING_MACRO_ID'; END IF;
  IF v_set=1 THEN
   BEGIN
    PERFORM public.bcp_web_set_ready(v_room,v_cmd,true);
    RAISE EXCEPTION 'TEST_READY_WITHOUT_BP_ACCEPTED';
   EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg=MESSAGE_TEXT;
    IF v_msg<>'BASIC_PLAN_RECORD_REQUIRED' THEN RAISE; END IF;
   END;
   PERFORM public.bcp_web_record_basic_plan_v2(v_room,v_cmt_ho,1::smallint,2::smallint,'QA HO situation','QA site response','QA evidence',false);
   IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(public.bcp_web_get_state(v_room,v_cmd)->'basic_plan') a WHERE a->>'role_key'='CMT_HO') THEN RAISE EXCEPTION 'TEST_CMD_REPORT_SCOPE'; END IF;
   SELECT a->>'session_token' INTO v_token FROM jsonb_array_elements(v_solo->'sessions') a WHERE a->>'role_key'='CMT_NKL';
    IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(public.bcp_web_get_state(v_room,v_cmc)->'basic_plan') a WHERE a->>'role_key'='CMT_HO') THEN RAISE EXCEPTION 'TEST_GLOBAL_CMC_SEES_HO'; END IF;
   IF EXISTS(SELECT 1 FROM jsonb_array_elements(public.bcp_web_get_state(v_room,v_token)->'basic_plan') a WHERE a->>'role_key'='CMT_HO') THEN RAISE EXCEPTION 'TEST_CMT_WRONG_SITE_REPORT_LEAK'; END IF;
   PERFORM public.bcp_web_record_basic_plan_v2(v_room,v_cmd,1::smallint,NULL,'QA combined assessment','QA proposal','QA known and unknown facts',false);
   PERFORM public.bcp_web_set_ready(v_room,v_cmd,true);
   IF NOT (public.bcp_web_get_state(v_room,v_cmd)->'me'->>'ready_to_lock')::boolean THEN RAISE EXCEPTION 'TEST_READY_AFTER_BP'; END IF;
   BEGIN
    PERFORM public.bcp_web_record_basic_plan_v2(v_room,v_cmd,2::smallint,2::smallint,'QA stale','QA stale','QA stale',false);
    RAISE EXCEPTION 'TEST_STALE_BP_ACCEPTED';
   EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg=MESSAGE_TEXT;
    IF v_msg<>'STALE_DECISION_CONTEXT' THEN RAISE; END IF;
   END;
   SELECT m.macro_id,array_agg(a.card_key ORDER BY a.action_no),sum(a.cash_cost) INTO v_macro,v_keys,v_price
   FROM bcp_private.web_macro_map_v2 m JOIN bcp_private.action_master a USING(card_key)
   WHERE a.site_type='Factory' AND a.owner_label='CMD' AND 'CMD'=ANY(a.allowed_roles)
   GROUP BY m.macro_id HAVING count(*) BETWEEN 2 AND 10 ORDER BY m.macro_id LIMIT 1;
   IF v_macro IS NULL THEN RAISE EXCEPTION 'TEST_MACRO_FIXTURE_MISSING'; END IF;
   -- Savepoint subtransactions roll back expected errors and temporary macro play.
   BEGIN
    PERFORM public.bcp_web_play_macro_v2(v_room,v_cmd,'PPD',v_macro,ARRAY[v_keys[1],v_keys[1]]);
    RAISE EXCEPTION 'TEST_DUPLICATE_NOT_REJECTED';
   EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg=MESSAGE_TEXT;
    IF v_msg<>'INVALID_MACRO_SELECTION' THEN RAISE; END IF;
   END;
   BEGIN
    PERFORM public.bcp_web_play_macro_v2(v_room,v_cmt_ho,'PPD',v_macro,v_keys);
    RAISE EXCEPTION 'TEST_WRONG_ROLE_NOT_REJECTED';
   EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg=MESSAGE_TEXT;
    IF v_msg NOT IN ('CARD_NOT_OWNED_BY_ROLE','WRONG_SITE') THEN RAISE; END IF;
   END;
   BEGIN
    v_before:=bcp_private.web_reserved_cash(v_room,1::smallint);
    v_result:=public.bcp_web_play_macro_v2(v_room,v_cmd,'PPD',v_macro,v_keys);
    v_after:=bcp_private.web_reserved_cash(v_room,1::smallint);
    IF (v_result->>'count')::int<>cardinality(v_keys) OR v_after-v_before<>v_price THEN RAISE EXCEPTION 'TEST_ATOMIC_MACRO_CASH'; END IF;
    RAISE EXCEPTION 'QA_MACRO_ROLLBACK_OK';
   EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_msg=MESSAGE_TEXT;
    IF v_msg<>'QA_MACRO_ROLLBACK_OK' THEN RAISE; END IF;
   END;
   IF bcp_private.web_reserved_cash(v_room,1::smallint)<>0 THEN RAISE EXCEPTION 'TEST_ROLLBACK_RESERVATION'; END IF;
  END IF;
  FOR v_round IN 1..4 LOOP
   PERFORM public.bcp_web_admin_override(v_room,v_admin,'reveal_twist');
   IF v_set=3 AND v_round=2 THEN
    BEGIN
     PERFORM public.bcp_web_record_basic_plan_v2(v_room,v_cmd,v_round::smallint,2::smallint,'QA stale twist','QA stale twist','QA stale twist',false);
     RAISE EXCEPTION 'TEST_STALE_TWIST_ACCEPTED';
    EXCEPTION WHEN OTHERS THEN
     GET STACKED DIAGNOSTICS v_msg=MESSAGE_TEXT;
     IF v_msg<>'STALE_DECISION_CONTEXT' THEN RAISE; END IF;
    END;
    PERFORM public.bcp_web_record_basic_plan_v2(v_room,v_cmd,v_round::smallint,3::smallint,'QA updated','QA update response','QA new facts',true);
    PERFORM public.bcp_web_set_ready(v_room,v_cmd,true);
   END IF;
   -- Execute contiguous macro segments only. A later re-entry to the same
   -- macro remains separate, preserving interleaved source action order.
   FOR v_action IN
    WITH mapped AS (
      SELECT s.*,m.macro_id,CASE WHEN a.owner_label='CMC' AND 'CMC'=ANY(a.allowed_roles) THEN 'CMC'
      WHEN 'CMD'=ANY(a.allowed_roles) THEN 'CMD'
      WHEN 'CMC'=ANY(a.allowed_roles) THEN 'CMC'
      WHEN 'CMT'=ANY(a.allowed_roles) OR 'LRTs'=ANY(a.allowed_roles) THEN 'CMT_'||s.site ELSE NULL END role_key,
      CASE WHEN s.source='Base' THEN 0 ELSE 1 END phase_no
      FROM bcp_private.scenario_actions s JOIN bcp_private.action_master a USING(card_key)
      JOIN bcp_private.web_macro_map_v2 m USING(card_key)
      WHERE s.scenario_set=v_set AND s.round_no=v_round
    ), ordered AS (
      SELECT *, row_number() OVER (ORDER BY site,chp_code,phase_no,seq,action_no) ord,
      row_number() OVER (PARTITION BY site,chp_code,source,macro_id,role_key ORDER BY phase_no,seq,action_no) grp_ord
      FROM mapped
    )
    SELECT site, chp_code, source, macro_id, role_key, array_agg(card_key ORDER BY ord) card_keys, min(ord) first_ord
    FROM ordered GROUP BY site,chp_code,source,macro_id,role_key,(ord-grp_ord) ORDER BY first_ord
   LOOP
    IF v_action.role_key IS NULL THEN RAISE EXCEPTION 'TEST_NO_ROLE_FOR_MACRO %',v_action.macro_id; END IF;
    SELECT s->>'session_token' INTO v_token FROM jsonb_array_elements(v_solo->'sessions') s WHERE s->>'role_key'=v_action.role_key;
    v_result:=public.bcp_web_play_macro_v2(v_room,v_token,v_action.site,v_action.macro_id,v_action.card_keys);
    IF (v_result->>'count')::int<>cardinality(v_action.card_keys) THEN RAISE EXCEPTION 'TEST_BATCH_COVERAGE'; END IF;
   END LOOP;
   SELECT coalesce(sum(cash_cost),0) INTO v_expected FROM bcp_private.scenario_actions WHERE scenario_set=v_set AND round_no=v_round;
   IF bcp_private.web_reserved_cash(v_room,v_round::smallint)<>v_expected THEN RAISE EXCEPTION 'TEST_ROUND_CASH S% R%',v_set,v_round; END IF;
   v_result:=public.bcp_web_admin_override(v_room,v_admin,'end_round');
   IF (v_result->'result'->'result'->>'cash_used_round')::bigint IS DISTINCT FROM v_expected THEN RAISE EXCEPTION 'TEST_COMMITTED_CASH S% R%',v_set,v_round; END IF;
   IF (v_result->'result'->'result'->>'bc_loss')::int<>0 THEN RAISE EXCEPTION 'TEST_PERFECT_PLAY_BC S% R% loss %',v_set,v_round,v_result->'result'->'result'->>'bc_loss'; END IF;
  END LOOP;
  SELECT coalesce(sum(cash_cost),0) INTO v_expected FROM bcp_private.scenario_actions WHERE scenario_set=v_set;
  IF (SELECT cash_remaining FROM public.bcp_web_rooms WHERE id=v_room) <> 11000000-v_expected THEN RAISE EXCEPTION 'TEST_FINAL_CASH'; END IF;
  IF (SELECT status FROM public.bcp_web_rooms WHERE id=v_room)<>'completed' THEN RAISE EXCEPTION 'TEST_NOT_COMPLETED'; END IF;
 END LOOP;
END $regression$;
