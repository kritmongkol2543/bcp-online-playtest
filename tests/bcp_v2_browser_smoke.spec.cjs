const { test, expect } = require('@playwright/test');

test.beforeEach(async ({ page }) => {
  page.on('console',msg=>{if(msg.type()==='error')console.log('BROWSER_CONSOLE_ERROR',msg.text());});
  page.on('pageerror',e=>console.log('BROWSER_PAGEERROR',e.message));
  await page.route('**/fonts.googleapis.com/**', route => route.abort());
  await page.route('**/fonts.gstatic.com/**', route => route.abort());
  await page.route(/https:\/\/esm\.sh\/@supabase\/supabase-js@2.*/, route =>
    route.fulfill({ status: 200, contentType: 'application/javascript',
      body: 'export function createClient(){return globalThis.__mockSupabaseClient;}' })
  );
  await page.addInitScript(() => {
    const roomId='11111111-1111-4111-8111-111111111111';
    const roles=['CMC','CMD','CMT_HO','CMT_PPD','CMT_NKL'];
    globalThis.__mockCalls=[];
    globalThis.__fakeState={
      room:{id:roomId,code:'TEST12',title:'BCP UI Smoke',status:'playing',current_round:1,
        scenario_set:3,revision:1,starting_cash:11000000,cash_remaining:11000000,
        cash_available:11000000,cash_reserved:0,cash_committed:11000000,
        business_continuity:100,timer_seconds:900,twist_at_remaining:360,
        round_started_at:new Date().toISOString(),twist_revealed:false,
        rules_version:'basic-plan-macro-v2',paused_at:null},
      me:{id:'member-CMD',role_key:'CMD',display_name:'Tester',ready_to_lock:false,is_admin:false,is_bot:false},
      members:roles.map((role,i)=>({id:'member-'+role,role_key:role,display_name:'User '+role,online:true,is_admin:false,is_bot:false,
        ready_to_lock:false,joined_at:new Date().toISOString()})),
      story:{big_story:'ARV-29 ขยายวง',site_story:null,twist_story:null,site_twist_story:null},
      hand:[
        {card_key:'HO:CHP-2:1',chp_code:'CHP-2',macro_id:'M-H-001',macro_title:'ประเมินและประสานงาน',
          action_no:1,title:'แจ้งเหตุส่วนกลาง',detail:'ประเมินเบื้องต้น',role:'CMD',cash_cost:12000},
        {card_key:'HO:CHP-2:2',chp_code:'CHP-2',macro_id:'M-H-001',macro_title:'ประเมินและประสานงาน',
          action_no:2,title:'รวบรวมรายงาน',detail:'ข้อมูลจากหน้างาน',role:'CMD',cash_cost:9000},
        {card_key:'Factory:CHP-2:3',chp_code:'CHP-2',macro_id:'M-F-001',macro_title:'ประสานโรงงาน',
          action_no:3,title:'สั่งประเมินโรงงาน',detail:'พื้นที่โรงงาน',role:'CMD',cash_cost:15000}
      ],
      decks:[],placements:[],round_results:[],basic_plan:[],
      server_now:new Date().toISOString()
    };
    globalThis.__mockSupabaseClient={
      rpc:async(name,args)=>{
        globalThis.__mockCalls.push({name,args});
        if(name==='bcp_web_rules_version')return {data:'basic-plan-macro-v2',error:null};
        if(name==='bcp_web_get_state')return {data:structuredClone(globalThis.__fakeState),error:null};
        if(name==='bcp_web_record_basic_plan_v2'){
          globalThis.__fakeState.basic_plan=[
            ...globalThis.__fakeState.basic_plan.filter(x=>x.role_key!==globalThis.__fakeState.me.role_key),
            {role_key:globalThis.__fakeState.me.role_key,crisis_level:args.p_crisis_level,
             situation:args.p_situation,proposed_response:args.p_proposed_response,rationale:args.p_rationale,
             twist_reviewed:args.p_twist_reviewed}];
          return {data:{saved:true},error:null};
        }
        if(name==='bcp_web_play_macro_v2')return {data:{count:args.p_card_keys.length},error:null};
        if(name==='bcp_web_set_ready'){globalThis.__fakeState.me.ready_to_lock=!!args.p_ready;
          return {data:{round_locked:false},error:null};}
        return {data:{},error:null};
      },
      channel:()=>({on(){return this;},subscribe(cb){cb?.('SUBSCRIBED');return this;}}),
      removeChannel:()=>Promise.resolve()
    };
    localStorage.setItem('bcp_online_playtest_session_v2',JSON.stringify({roomId,token:'QA_SESSION'}));
  });
});

test('one CMC, one CMD, three CMT; five-player Ready indicator',async({page})=>{
  const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.goto('http://127.0.0.1:8765/',{waitUntil:'domcontentloaded'});
  await page.waitForTimeout(700);
  console.log('BROWSER_STATE_DIAGNOSTIC',JSON.stringify(await page.evaluate(()=>({
   body:document.querySelector('#app')?.innerText?.slice(0,650),toast:document.querySelector('#toast-root')?.innerText,location:location.href,
   mockReady:!!globalThis.__mockSupabaseClient,
   calls:globalThis.__mockCalls?.slice(0,8)
  }))));
  await expect(page.locator('#readyBtn')).toBeVisible();
  await expect(page.locator('.stat-ready')).toContainText('5');
  await expect(page.locator('.team-panel')).toContainText('CMC');
  await expect(page.locator('.team-panel')).toContainText('CMD');
  await expect(page.locator('.team-panel')).toContainText('CMT/LRTs');
  expect(await page.locator('.member-list .member').count()).toBeGreaterThanOrEqual(5);
  expect(errors).toEqual([]);
});

test('Macro grouping selects all checked children and calls atomic API',async({page})=>{
  const errors=[];page.on('pageerror',e=>errors.push(e.message));page.on('dialog',d=>d.accept());
  await page.goto('http://127.0.0.1:8765/',{waitUntil:'domcontentloaded'});
  await page.locator('[data-private-chp="CHP-2"]').click();
  const group=page.locator('[data-macro-group="M-H-001"]');
  await expect(group).toBeVisible();
  await group.locator('summary').click();
  await expect(group.locator('[data-macro-child]')).toHaveCount(2);
  await group.locator('[data-macro-child]').nth(0).check();
  await group.locator('[data-macro-child]').nth(1).check();
  await expect(group.locator('[data-macro-total]')).toContainText('21,000');
  await group.locator('[data-macro-apply]').click();
  await expect.poll(()=>page.evaluate(()=>globalThis.__mockCalls.filter(x=>x.name==='bcp_web_play_macro_v2').length)).toBe(1);
  const call=await page.evaluate(()=>globalThis.__mockCalls.find(x=>x.name==='bcp_web_play_macro_v2'));
  expect(call.args.p_card_keys).toEqual(['HO:CHP-2:1','HO:CHP-2:2']);
  expect(call.args.p_site).toBe('HO');
  expect(errors).toEqual([]);
});

test('Basic Plan form records decision for central CMD',async({page})=>{
  const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.goto('http://127.0.0.1:8765/',{waitUntil:'domcontentloaded'});
  await expect(page.locator('#basicPlanPanel')).toBeVisible();
  await page.locator('#bpLevel').selectOption('2');
  await page.locator('#bpSituation').fill('HO และโรงงานพบความเสี่ยง');
  await page.locator('#bpResponse').fill('รายงานและประสาน CMC');
  await page.locator('#bpRationale').fill('ใช้ข้อมูลจากทุก Site ประกอบการตัดสินใจ');
  await page.locator('#bpSave').click();
  await expect.poll(()=>page.evaluate(()=>globalThis.__mockCalls.filter(x=>x.name==='bcp_web_record_basic_plan_v2').length)).toBe(1);
  const call=await page.evaluate(()=>globalThis.__mockCalls.find(x=>x.name==='bcp_web_record_basic_plan_v2'));
  expect(call.args.p_crisis_level).toBe(2);
  await expect(page.locator('.bp-record')).toContainText('HO และโรงงานพบความเสี่ยง');
  expect(errors).toEqual([]);
});
