import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } from './config.js';

const sb = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
  auth: { persistSession:false, autoRefreshToken:false, detectSessionInUrl:false }
});

const $ = (s,root=document)=>root.querySelector(s);
const $$ = (s,root=document)=>[...root.querySelectorAll(s)];
const esc = (v='')=>String(v).replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const money = n => new Intl.NumberFormat('th-TH').format(Number(n||0));
const ROLE_LABEL = {
  CMC_HO:'CMC · HO', CMC_PPD:'CMC · PPD', CMC_NKL:'CMC · NKL',
  CMD:'CMD · CENTRAL',
  CMT_HO:'CMT/LRTs · HO', CMT_PPD:'CMT/LRTs · PPD', CMT_NKL:'CMT/LRTs · NKL'
};
const ROLES = Object.keys(ROLE_LABEL);
const CHP_CATALOG = Object.freeze({
  'CHP-1':{short:"Air Pollution",full:"มลภาวะหมอกควัน / มลพิษทางอากาศ"},
  'CHP-2':{short:"Infectious Disease",full:"การแพร่ระบาดของโรคติดต่อ"},
  'CHP-3':{short:"Fire & Smoke",full:"เพลิงไหม้ / ควันไฟ"},
  'CHP-4':{short:"Flood",full:"น้ำท่วม"},
  'CHP-5':{short:"Earthquake",full:"แผ่นดินไหว"},
  'CHP-6':{short:"Bomb Threat",full:"การขู่วางระเบิด"},
  'CHP-7':{short:"Civil Unrest",full:"การชุมนุมประท้วง / เหตุความไม่สงบในบ้านเมือง"},
  'CHP-8':{short:"Severe Weather",full:"เหตุสภาพอากาศรุนแรง"},
  'CHP-9':{short:"Active Shooter",full:"สถานการณ์ผู้ก่อเหตุกราดยิง"},
  'CHP-10':{short:"Gas Leak",full:"เหตุการณ์แก๊สรั่ว"},
  'CHP-11':{short:"Oil / Chemical Spill",full:"การรั่วไหลของน้ำมันและสารเคมี"},
  'CHP-12':{short:"Supply Chain Crisis",full:"วิกฤตห่วงโซ่อุปทานและพลังงานขาดแคลน"},
  'CHP-13':{short:"Cyberattack",full:"การโจมตีทางไซเบอร์"},
  'CHP-14':{short:"Reputation Crisis",full:"ความเสียหายด้านชื่อเสียงภาพลักษณ์องค์กร"}
});
function chpMeta(code){return CHP_CATALOG[code]||{short:code,full:code};}
const STORE='bcp_online_playtest_session_v2';
const RULES_VERSION='basic-plan-macro-v2';
const expandedMacros=new Set();
const checkedMacroChildren=new Set();
let macroScope='';
let basicPlanDraft=null;

let session = null;
try { session=JSON.parse(localStorage.getItem(STORE)||'null'); } catch { try{localStorage.removeItem(STORE);}catch{} }
let state = null;
let channel = null;
let clockTimer = null;
let refreshTimer = null;
let heartbeatTimer = null;
let busy = false;
let selectedCard = null;
let selectedChp = null;
let serverOffsetMs = 0;
let connectionState = navigator.onLine ? 'connecting' : 'offline';
let pendingRequests = 0;
let clockActionPending=false;
let renderedGameKey=null;
let draggingAction=false;
let pendingGameRender=false;
let queuedRefresh=false;
let queuedFirstRefresh=false;
let realtimeDebounceTimer=null;

function saveSession(v){ session=v; try{v?localStorage.setItem(STORE,JSON.stringify(v)):localStorage.removeItem(STORE);}catch{} }
function requestStarted(){
  pendingRequests++;
  document.body.classList.add('network-busy');
}
function requestFinished(){
  pendingRequests=Math.max(0,pendingRequests-1);
  if(!pendingRequests) document.body.classList.remove('network-busy');
}
function setButtonBusy(btn,on,label='กำลังทำงาน…'){
  if(!btn)return;
  if(on){
    if(btn.dataset.busy==='1')return;
    btn.dataset.busy='1';
    btn.dataset.oldHtml=btn.innerHTML;
    btn.disabled=true;
    btn.innerHTML='<span class="btn-spinner" aria-hidden="true"></span><span>'+esc(label)+'</span>';
  }else{
    if(btn.dataset.busy!=='1')return;
    btn.disabled=false;
    btn.innerHTML=btn.dataset.oldHtml||btn.innerHTML;
    delete btn.dataset.busy;
    delete btn.dataset.oldHtml;
  }
}
async function withButtonBusy(btn,label,fn){
  setButtonBusy(btn,true,label);
  try{return await fn();}
  finally{setButtonBusy(btn,false);}
}
function pulseButton(btn){
  if(!btn||btn.disabled)return;
  btn.classList.remove('tap-feedback');
  void btn.offsetWidth;
  btn.classList.add('tap-feedback');
  setTimeout(()=>btn.classList.remove('tap-feedback'),220);
}
function cardSiteType(card){ return String(card?.card_key||'').split(':')[0]||''; }
function cardByKey(key){ return (state?.hand||[]).find(c=>c.card_key===key)||null; }
function chpSort(a,b){ return Number(String(a).replace(/\D/g,''))-Number(String(b).replace(/\D/g,'')); }
function ownedChps(){ return [...new Set((state?.hand||[]).map(c=>c.chp_code))].sort(chpSort); }
function validTargetSites(card,role=state?.me?.role_key){
  if(!card||!role)return [];
  const targets=cardSiteType(card)==='HO'?['HO']:cardSiteType(card)==='Factory'?['PPD','NKL']:[];
  if(role==='CMD')return targets;
  const site=roleSite(role);
  return site&&targets.includes(site)?[site]:[];
}
function adminToken(){ return session?.adminToken||session?.token; }
function hasAdminControl(){ return !!(state?.me?.is_admin||session?.adminToken); }
function roleSite(role=''){ const key=String(role||'');return key.endsWith('_HO')?'HO':key.endsWith('_PPD')?'PPD':key.endsWith('_NKL')?'NKL':null; }
function toast(msg,type=''){ const el=document.createElement('div'); el.className='toast '+type; el.textContent=msg; $('#toast-root').append(el); setTimeout(()=>el.remove(),3600); }
function errText(e){
  return (e?.message||String(e||'Error'))
    .replace('ALL_7_ROLES_REQUIRED','ต้องกำหนด Role ให้ครบ 7 Role ก่อนเริ่ม')
    .replace('ALL_7_PLAYERS_MUST_BE_READY','ต้องมี Ready ครบทั้ง 7 Role ก่อนจบรอบ')
    .replace('ALL_7_ROLES_MUST_BE_ONLINE','Role ครบแล้ว แต่ยังมีผู้เล่น Offline — ให้กลับเข้าเกมหรือเปลี่ยนผู้เล่นก่อนเริ่ม')
    .replace('ADMIN_STILL_ONLINE','Admin เดิมยังใช้งานอยู่ จึงรับสิทธิ์แทนไม่ได้')
    .replace('INSUFFICIENT_CASH','Cash Available ไม่เพียงพอ เนื่องจากมีการกันวงเงินให้ Action อื่นอยู่')
    .replace('CARD_ALREADY_USED','การ์ดใบนี้ถูกใช้ใน Site นี้แล้ว')
    .replace('ADMIN_REQUIRED','เฉพาะ Admin เท่านั้นที่ใช้คำสั่งนี้ได้')
    .replace('ROLE_REQUIRED','ยังไม่ได้รับ Role')
    .replace('SITE_ROLE_REQUIRED','Role นี้ไม่มีสิทธิ์ใช้การ์ดกับ Site ที่เลือก')
    .replace('GAME_NOT_PLAYING','เกมยังไม่ได้เริ่ม')
    .replace('GAME_ALREADY_STARTED','เกมเริ่มแล้ว ห้องปิดรับผู้เล่นใหม่')
    .replace('ROOM_CLOSED','ห้องนี้ปิดแล้ว')
    .replace('DISPLAY_NAME_TAKEN','ชื่อนี้มีผู้ใช้อยู่ในห้องแล้ว กรุณาใช้ชื่ออื่น')
    .replace('ROOM_MEMBER_LIMIT','ห้องนี้มีผู้เข้าร่วมถึงจำนวนสูงสุดแล้ว')
    .replace('DECK_HAS_ACTIVE_CARDS','นำ Action Card ออกจาก Deck ให้หมดก่อนจึงจะลบ Deck ได้')
    .replace('ROOM_CREATION_RATE_LIMIT','มีการสร้างห้องจำนวนมากเกินไป กรุณาลองใหม่ภายหลัง')
    .replace('ACTIVE_ROOM_LIMIT','ระบบมีห้องที่กำลังใช้งานถึงขีดจำกัดชั่วคราว')
    .replace('ROOM_NOT_FOUND','ไม่พบห้องเกม')
    .replace('LAST_ACTIVE_PARTICIPANT_CONFIRM_CLOSE','คุณเป็นคนสุดท้าย หากออก ห้องจะถูกปิดถาวร')
    .replace('ROLE_HOLDER_STILL_ONLINE','เจ้าของ Role เดิมยัง Online อยู่')
    .replace('TARGET_ALREADY_HAS_ROLE','ผู้เล่นนี้มี Role อยู่แล้ว')
    .replace('SOLO_REVEAL_TWIST_FIRST','Round นี้มี Twist — เปิด Twist แล้วตรวจและปรับการ์ดก่อนจบรอบ')
    .replace('SOLO_TEST_7_VIRTUAL_ROLES_REQUIRED','ต้องเป็นห้องทดสอบที่มี Virtual Roles ครบ 7 คน')
    .replace('SOLO_TEST_ONLY','ใช้ได้เฉพาะห้อง Solo Test')
    .replace('CLEAR_ROLE_ASSIGNMENTS_BEFORE_SOLO_TEST','ยกเลิกคำเชิญ Role ที่กำลัง WAITING และถอน Role ที่ยืนยันแล้ว ก่อนเปิด Solo Test')
    .replace('NO_PENDING_ROLE','คำเชิญ Role นี้ถูกยกเลิกหรือมีการมอบหมายใหม่แล้ว')
    .replace('ROLE_CONFIRMATION_LOBBY_ONLY','การยืนยัน Role ทำได้เฉพาะก่อนเริ่มเกม')
    .replace('ACTIVE_ROLE_REQUIRED','ต้องยืนยันและได้รับ Role ก่อนเปิดคู่มือ CHP')
    .replace('ROLE_ALREADY_ACCEPTED','Role นี้มีผู้ยืนยันรับหน้าที่แล้ว')
    .replace('BASIC_PLAN_RECORD_REQUIRED','บันทึกการประเมินและการตอบสนองตาม Basic Plan ก่อน Ready และทบทวนหลังเปิด Twist')
    .replace('STALE_DECISION_CONTEXT','สถานการณ์เปลี่ยนแล้ว กรุณาตรวจ Round และ Twist ล่าสุด')
    .replace('INVALID_BASIC_PLAN_RECORD','กรอกข้อมูลทั้งสามช่องให้ครบ (ไม่เกิน 1,200 ตัวอักษรต่อช่อง)')
    .replace('V2_BACKEND_NOT_READY','ระบบ V2 ยังไม่เปิดใช้งานกับฐานข้อมูลนี้')
    .replace('INVALID_MACRO_SELECTION','เลือกรายการย่อยที่อยู่ใน Macro เดียวกัน โดยไม่เลือกรายการซ้ำ')
    .replace('CARD_CHP_MISMATCH','Action ไม่ตรงกับ CHP ของ Deck')
    .replace('WRONG_SITE','Role นี้รับผิดชอบคนละ Site')
    .replace('CARD_NOT_OWNED_BY_ROLE','Action นี้ไม่อยู่ในขอบเขต Role ของคุณ')
    .replace('GAME_PAUSED','เกมถูก Pause อยู่');
}
async function rpc(name,args={}){
  const showActivity=name!=='bcp_web_heartbeat';
  if(showActivity)requestStarted();
  try{
    const {data,error}=await sb.rpc(name,args);
    if(error)throw error;
    return data;
  }finally{
    if(showActivity)requestFinished();
  }
}
function connectionBadge(){
  const map={online:['LIVE','online'],connecting:['CONNECTING','connecting'],degraded:['SYNC','degraded'],offline:['OFFLINE','offline']};
  const [label,cls]=map[connectionState]||map.connecting;
  return '<span id="connectionBadge" class="connection-badge '+cls+'"><i></i>'+label+'</span>';
}
function setConnectionState(next){
  connectionState=next;
  const el=$('#connectionBadge');
  if(!el)return;
  const map={online:['LIVE','online'],connecting:['CONNECTING','connecting'],degraded:['SYNC','degraded'],offline:['OFFLINE','offline']};
  const [label,cls]=map[next]||map.connecting;
  el.className='connection-badge '+cls;
  el.innerHTML='<i></i>'+label;
}

function topbar(extra=''){
  const displayButton=state?.room&&hasAdminControl()&&['lobby','playing','completed'].includes(state.room.status)
    ?'<button class="btn small display-launch" type="button" data-open-central-display title="เปิดหน้าจอภาพรวมสำหรับจอกลาง">◩ CENTRAL DISPLAY ↗</button><button class="btn small ghost display-revoke" type="button" data-stop-central-display title="ยกเลิกสิทธิ์จอกลางที่เปิดอยู่">REVOKE</button>':'';
  return '<header class="topbar"><div class="brand"><img class="brand-logo" src="./assets/tccc-learning-lab.webp" alt="TCCC Learning Lab"><div class="brand-product"><b>BCP PLAYTEST</b><small>Business Continuity Simulation</small></div></div><div class="top-actions">'+connectionBadge()+displayButton+extra+'</div></header>';
}
function shell(html,extra=''){ renderedGameKey=null; $('#app').innerHTML='<div class="shell">'+topbar(extra)+html+'</div>'; }

function landing(){
  document.getElementById('roleInviteOverlay')?.remove();
  stopRealtime(); state=null;
  shell('<main class="landing"><section class="hero panel"><div class="learning-band"><span></span>TCCC LEARNING LAB · TEAM CRISIS SIMULATION</div><span class="eyebrow">BUSINESS CONTINUITY / ONLINE PLAYTEST</span><h1>ตัดสินใจ<br>เมื่อข้อมูลไม่ครบ</h1><p>เกมจำลองการรับมือวิกฤตสำหรับ 7 บทบาท แต่ละคนมีข้อมูลและการ์ดเฉพาะตัว ก่อนร่วมกันตัดสินใจบน Shared Timeline</p><div class="hero-grid"><div><small>01</small><b>7 Roles</b><span>CMD กลาง ×1 · CMC ×3 · CMT/LRTs ×3</span></div><div><small>02</small><b>4 Rounds</b><span>Scenario → Decision → Twist → Lock</span></div><div><small>03</small><b>Realtime</b><span>Private CHP Decks → Shared Timeline</span></div></div></section><section class="panel join-panel"><div class="join-kicker">ENTER SIMULATION</div><div class="tabs"><button id="tabJoin" class="tab active">Join Room</button><button id="tabCreate" class="tab">Create Room</button></div><div id="joinForm"><label>ชื่อผู้เล่น<input id="playerName" maxlength="60" placeholder="ชื่อที่ใช้ในเกม"></label><label>Room Code<input id="roomCode" maxlength="6" class="code-input" placeholder="ABC123"></label><button id="joinBtn" class="btn primary">JOIN ROOM</button></div><div id="createForm" hidden><label>ชื่อผู้ดูแลห้อง<input id="adminName" maxlength="60" placeholder="ชื่อที่ใช้ดูแลห้อง"></label><label>ชื่อห้อง<input id="roomTitle" maxlength="100" value="BCP Online Playtest"></label><button id="createBtn" class="btn primary">CREATE ROOM</button></div>'+(session?'<button id="resumeBtn" class="btn ghost full">RESUME SESSION</button>':'')+'</section></main>');
  $('#tabJoin').onclick=()=>{ $('#joinForm').hidden=false; $('#createForm').hidden=true; $('#tabJoin').classList.add('active'); $('#tabCreate').classList.remove('active'); };
  $('#tabCreate').onclick=()=>{ $('#joinForm').hidden=true; $('#createForm').hidden=false; $('#tabCreate').classList.add('active'); $('#tabJoin').classList.remove('active'); };
  $('#roomCode').oninput=e=>e.target.value=e.target.value.toUpperCase().replace(/[^A-Z0-9]/g,'');
  $('#joinBtn').onclick=e=>joinRoom(e.currentTarget);
  $('#createBtn').onclick=e=>createRoom(e.currentTarget);
  if($('#resumeBtn')) $('#resumeBtn').onclick=()=>refresh(true);
}
async function createRoom(btn){
  const name=$('#adminName').value.trim(),title=$('#roomTitle').value.trim();
  if(!name)return toast('กรอกชื่อ Admin','error');
  return withButtonBusy(btn,'กำลังสร้างห้อง…',async()=>{
    try{
      await requireV2Backend();
      const d=await rpc('bcp_web_create_room',{p_title:title,p_display_name:name});
      saveSession({roomId:d.room.id,token:d.session_token});
      await refresh(true);
    }catch(e){toast(errText(e),'error');}
  });
}
async function joinRoom(btn){
  const name=$('#playerName').value.trim(),code=$('#roomCode').value.trim();
  if(!name||code.length!==6)return toast('กรอกชื่อและ Room Code 6 ตัว','error');
  return withButtonBusy(btn,'กำลังเข้าห้อง…',async()=>{
    try{
      await requireV2Backend();
      const d=await rpc('bcp_web_join_room',{p_code:code,p_display_name:name});
      saveSession({roomId:d.room.id,token:d.session_token});
      await refresh(true);
    }catch(e){toast(errText(e),'error');}
  });
}

async function requireV2Backend(){
  let version;
  try{version=await rpc('bcp_web_rules_version');}catch(e){throw new Error('V2_BACKEND_NOT_READY');}
  if(version!==RULES_VERSION)throw new Error('V2_BACKEND_NOT_READY');
}
function gameplayFingerprint(data){
  if(!data?.room)return '';
  // Ignore heartbeat-only timestamps and signal revisions: they do not change
  // any visible game decision or control, and should never rebuild the UI.
  return JSON.stringify({
    ...data,server_now:null,
    room:{...data.room,revision:data.room.status==='completed'?data.room.revision:null},
    members:(data.members||[]).map(m=>({...m,last_seen_at:null}))
  });
}
async function refresh(first=false){
  if(!session)return;
  if(busy){queuedRefresh=true;queuedFirstRefresh=queuedFirstRefresh||first;return;}
  busy=true;
  const requestedRoom=session.roomId,requestedToken=session.token;
  const previousState=state;
  try{
    const nextState=await rpc('bcp_web_get_state',{p_room_id:requestedRoom,p_session_token:requestedToken});
    if(!session||session.roomId!==requestedRoom||session.token!==requestedToken){
      queuedRefresh=true;queuedFirstRefresh=true;
      return; // old session reply must never overwrite the newly selected Role
    }
    if(nextState?.room?.rules_version!==RULES_VERSION){
      stopRealtime(); state=null; shell('<main class="page"><section class="panel"><h2>V2 BACKEND NOT READY</h2><p>เวอร์ชันหน้าจอและฐานข้อมูลไม่ตรงกัน กรุณาใช้ระบบเดิมระหว่างรอ Migration</p><button id="versionExit" class="btn primary">กลับหน้าแรก</button></section></main>');
      $('#versionExit').onclick=()=>{saveSession(null);landing();};return;
    }
    const nextMacroScope=[nextState.room.id,nextState.room.current_round,nextState.me.role_key].join('|');
    if(macroScope!==nextMacroScope){macroScope=nextMacroScope;expandedMacros.clear();checkedMacroChildren.clear();basicPlanDraft=null;}
    state=nextState;
    if(previousState?.room?.id===state?.room?.id &&
       previousState?.room?.current_round===state?.room?.current_round &&
       previousState?.me?.ready_to_lock && !state?.me?.ready_to_lock &&
       state?.room?.status==='playing'){
      const changedTwist=!previousState.room.twist_revealed&&state.room.twist_revealed;
      toast(changedTwist?'CRISIS UPDATE เปิดแล้ว · ต้องยืนยัน Ready อีกครั้ง':'Action หรือแผนทีมมีการเปลี่ยนแปลง · ระบบยกเลิก Ready เพื่อให้ทุก Role ตรวจใหม่','warning');
    }
    if(state?.server_now) serverOffsetMs=new Date(state.server_now).getTime()-Date.now();
    if(selectedChp && !(state.hand||[]).some(c=>c.chp_code===selectedChp)){
      selectedChp=null;
      selectedCard=null;
    }
    setConnectionState('online');
    const kind=state?.room?.status;
    const viewMatches=kind==='playing'
      ?renderedGameKey===[state.room.id,state.room.current_round,state.me?.role_key,
        hasAdminControl(),!!state.room.paused_at,(state.round_results||[]).length].join('|')
      :kind==='lobby'?!!document.querySelector('#app .lobby-grid')
      :kind==='completed'?!!document.querySelector('#app .debrief-page')
      :false;
    if(!(viewMatches&&previousState?.room?.status===kind&&
      previousState.room.id===state.room.id&&
      gameplayFingerprint(previousState)===gameplayFingerprint(state))){
      render();
    }
    if(first) startRealtime();
  }catch(e){
    setConnectionState(navigator.onLine?'degraded':'offline');
    if(first){ toast('Session ใช้งานไม่ได้: '+errText(e),'error'); saveSession(null); landing(); }
  }finally{
    busy=false;
    if(queuedRefresh){
      const retryFirst=queuedFirstRefresh;
      queuedRefresh=false;queuedFirstRefresh=false;
      setTimeout(()=>refresh(retryFirst),100);
    }
  }
}
function render(){
  if(!state) return landing();
  if(state.room.status==='closed') return closedRoom();
  if(state.room.status==='lobby') return lobby();
  if(state.room.status==='completed') return debrief();
  game();
}
function closedRoom(){
  document.getElementById('roleInviteOverlay')?.remove();
  stopRealtime();
  const reason={
    last_participant_left:'ผู้เล่นคนสุดท้ายออกจากห้อง',
    admin_closed:'Admin ปิดห้อง',
    solo_test_closed:'ปิดห้องทดสอบ Solo',
    lobby_inactive:'Lobby ไม่มีการใช้งานเกิน 30 นาที',
    playing_abandoned:'ไม่มีผู้เล่น Online เกิน 60 นาที'
  }[state.room.close_reason]||'Session ถูกปิด';
  shell('<main class="page"><section class="panel closed-panel"><span class="eyebrow">SESSION CLOSED</span><h1>ห้องนี้ถูกปิดแล้ว</h1><p>'+esc(reason)+'</p><p class="muted">Room Code นี้ใช้เข้าห้องอีกไม่ได้ ข้อมูลการเล่นจะถูกเก็บตามระยะเวลาที่ระบบกำหนด</p><button id="clearClosedBtn" class="btn primary">กลับหน้าแรก</button></section></main>');
  $('#clearClosedBtn').onclick=()=>{saveSession(null);landing();};
}
async function leave(btn){
  if(!session||!state) return landing();
  if(session.soloSessions?.length){
    if(!confirm('ออกจาก Solo Test? ห้องทดสอบนี้จะถูกปิดถาวร'))return;
    return withButtonBusy(btn,'กำลังออก…',async()=>{
      try{await rpc('bcp_web_close_room',{p_room_id:state.room.id,p_session_token:adminToken(),p_reason:'solo_test_closed'});}catch{}
      saveSession(null);
      landing();
    });
  }
  if(!confirm(state.room.status==='completed'?'ออกจากผลสรุป Session นี้?':'ออกจากห้องเกม?'))return;
  return withButtonBusy(btn,'กำลังออก…',async()=>{
    try{
      await rpc('bcp_web_leave_room',{p_room_id:state.room.id,p_session_token:session.token,p_confirm_close:false});
    }catch(e){
      if((e?.message||'').includes('LAST_ACTIVE_PARTICIPANT_CONFIRM_CLOSE')){
        if(!confirm('คุณเป็นผู้เล่นคนสุดท้าย หากออกตอนนี้ ห้องจะถูกปิดถาวรและ Join กลับด้วย Room Code เดิมไม่ได้\n\nยืนยันออกและปิดห้อง?'))return;
        try{await rpc('bcp_web_leave_room',{p_room_id:state.room.id,p_session_token:session.token,p_confirm_close:true});}
        catch(e2){return toast(errText(e2),'error');}
      }else return toast(errText(e),'error');
    }
    saveSession(null);
    landing();
  });
}

function lobby(){
  const members=state.members||[];
  const assigned=new Set(members.filter(x=>x.role_key).map(x=>x.role_key));
  const roleCards=ROLES.map(r=>{
    const holder=members.find(m=>m.role_key===r);
    const pending=members.find(m=>m.pending_role_key===r);
    const chosen=holder||pending;
    const options='<option value="">— SELECT PLAYER —</option>'+members.map(m=>'<option value="'+m.id+'" '+(chosen?.id===m.id?'selected':'')+'>'+esc(m.display_name)+(m.is_admin?' · Admin':'')+'</option>').join('');
    const progress=holder?'<small class="role-confirmed">✓ CONFIRMED · '+esc(holder.display_name)+'</small>':pending?'<small class="role-awaiting"><span class="wait-pulse"></span> WAITING FOR CONFIRMATION</small><small class="role-pending-person">'+esc(pending.display_name)+' · ยังไม่ได้กดยืนยัน</small>':'<small>UNASSIGNED</small>';
    return '<div class="role-card '+(pending?'role-pending':'')+'"><div><b>'+esc(ROLE_LABEL[r])+'</b>'+progress+'</div>'+(state.me.is_admin?'<select data-role="'+r+'" class="select role-select" aria-label="Assign '+esc(r)+'">'+options+'</select>':'')+'</div>';
  }).join('');
  const memberList=members.map(m=>'<div class="member"><span class="presence '+(m.is_bot?'bot':m.online?'online':'offline')+'"></span><div><b>'+esc(m.display_name)+'</b><small>'+esc(m.role_key?ROLE_LABEL[m.role_key]:m.pending_role_key?'WAITING · '+ROLE_LABEL[m.pending_role_key]:'UNASSIGNED')+(m.is_admin?' · Admin':'')+(m.is_bot?' · TEST ROLE':'')+'</small></div><span class="presence-label">'+(m.is_bot?'TEST':m.online?'ONLINE':'OFFLINE')+'</span></div>').join('');
  const soloActive=!!session.soloSessions?.length;
  const currentAdmin=members.find(m=>m.is_admin&&!m.is_bot);
  const offlineAdmin=currentAdmin&&!currentAdmin.online?currentAdmin:null;
  const canClaimAdmin=!state.me.is_admin&&(!currentAdmin||offlineAdmin);
  const extra=(state.me.is_admin?'<button id="closeRoomBtn" class="btn small danger-btn">CLOSE ROOM</button>':canClaimAdmin?'<button id="claimAdminBtn" class="btn small">TAKE ADMIN CONTROL</button>':'')+'<button id="leaveBtn" class="btn small ghost">EXIT</button>';
  shell('<main class="page"><div class="lobby-grid"><section class="panel"><span class="eyebrow">ROOM CODE</span><div class="room-code">'+esc(state.room.code)+'</div><h2>'+esc(state.room.title)+'</h2><p class="muted">แชร์ Room Code ให้ทีม จากนั้นกำหนด Role ให้ผู้เล่นก่อนเริ่มเกม</p>'+(state.me.is_admin?'<div class="admin-role-note"><b>ADMIN ≠ PLAYER ROLE</b><span>Admin ควบคุมห้องได้ และสามารถรับ Role เพื่อเล่นด้วย หรือเปิด Solo Test เพื่อทดลองครบทั้ง 7 Role บนอุปกรณ์เดียว</span></div><div class="solo-test-box"><div><b>SOLO TEST · 7 VIRTUAL ROLES</b><small>สลับทดสอบแต่ละ Role บนเครื่องเดียว และจบรอบได้จาก Admin Console</small></div><button id="soloBtn" class="btn '+(soloActive?'ghost':'primary')+'">'+(soloActive?'DISABLE SOLO TEST':'ENABLE SOLO TEST')+'</button></div>':'')+'<div class="member-list">'+memberList+'</div></section><section class="panel"><div class="panel-head"><div><h2>ROLE ASSIGNMENT</h2><p>Admin มอบหมาย Role → ผู้เล่นอ่านหน้าที่และกด ACCEPT ROLE → ครบ 7/7 จึงเริ่ม Simulation ได้</p></div><span class="badge">'+assigned.size+'/7</span></div><div class="role-grid">'+roleCards+'</div>'+(state.me.is_admin?'<div class="setup-grid"><label>SCENARIO SET<select id="scenarioSet" class="select"><option value="1">Scenario Set 1</option><option value="2">Scenario Set 2</option><option value="3" selected>ARV-29 v8 · โรคระบาดและ Supply Chain (2572)</option></select></label><label>STARTING CASH<input id="startingCash" class="input" type="number" value="11000000" step="1000"></label><label>ROUND DURATION (MIN)<input id="roundMinutes" class="input" type="number" min="1" max="60" value="15"></label><label>TWIST AT (MIN LEFT)<input id="twistMinutes" class="input" type="number" min="0" max="30" value="6"></label></div><button id="startBtn" class="btn primary full" '+(assigned.size===7?'':'disabled')+'>START SIMULATION</button>':'<div class="waiting-box">รอผู้ดูแลกำหนด Role และเริ่มเกม</div>')+'</section></div></main>',extra);
  $('#leaveBtn').onclick=e=>leave(e.currentTarget);
  if($('#closeRoomBtn')) $('#closeRoomBtn').onclick=e=>closeRoomNow(e.currentTarget);
  if($('#claimAdminBtn')) $('#claimAdminBtn').onclick=e=>claimAdmin(e.currentTarget);
  if($('#soloBtn')) $('#soloBtn').onclick=e=>toggleSoloTest(e.currentTarget);
  $$('.role-select').forEach(el=>el.onchange=async()=>{
    el.disabled=true;
    el.classList.add('control-loading');
    try{
      await rpc('bcp_web_assign_role',{p_room_id:state.room.id,p_session_token:session.token,p_member_id:el.value||members.find(x=>x.role_key===el.dataset.role||x.pending_role_key===el.dataset.role)?.id,p_role_key:el.value?el.dataset.role:null});
      await refresh();
    }catch(e){toast(errText(e),'error');}
    finally{el.disabled=false;el.classList.remove('control-loading');}
  });
  if($('#startBtn')) $('#startBtn').onclick=e=>startGame(e.currentTarget);
  syncRoleInvitation();
}
function openChpGuideModal(guide){
  document.getElementById('chpGuideOverlay')?.remove();
  const modal=document.createElement('div');
  modal.id='chpGuideOverlay';modal.className='bcp-guide-overlay';
  const points=(guide.points||[]).map(x=>'<li>'+esc(x)+'</li>').join('');
  modal.innerHTML='<section class="bcp-guide-modal" role="dialog" aria-modal="true" aria-labelledby="chpGuideTitle"><div class="guide-topline"><small>'+esc(guide.code)+' · CRISIS HANDLING PROCEDURES</small><button class="guide-close" type="button" aria-label="Close">×</button></div><h2 id="chpGuideTitle">'+esc(guide.title)+'</h2><p class="guide-lead">'+esc(guide.summary)+'</p><h3>ข้อควรพิจารณาตามแนวทาง CHP</h3><ul class="guide-points">'+points+'</ul><p class="guide-source">'+esc(guide.source)+' · เอกสารภายใน TCCC</p><div class="guide-footer"><small>คู่มือประกอบการตัดสินใจ ไม่ใช่เฉลยลำดับ Action</small><button class="guide-done btn primary" type="button">เข้าใจแล้ว</button></div></section>';
  document.body.appendChild(modal);
  const close=()=>modal.remove();
  modal.querySelector('.guide-close').onclick=close;
  modal.querySelector('.guide-done').onclick=close;
  modal.onclick=e=>{if(e.target===modal)close();};
  modal.onkeydown=e=>{if(e.key==='Escape')close();};
  modal.querySelector('.guide-close').focus({preventScroll:true});
}
const chpGuideCache=new Map();
async function showChpGuide(chp,button){
  if(!state?.room||!state.me.role_key)return;
  return withButtonBusy(button,'LOADING…',async()=>{
    try{
      const key=state.room.id+':'+chp;
      let guide=chpGuideCache.get(key);
      if(!guide){
        guide=await rpc('bcp_web_get_chp_guide',{p_room_id:state.room.id,p_session_token:session.token,p_chp_code:chp});
        chpGuideCache.set(key,guide);
      }
      openChpGuideModal(guide);
    }catch(e){toast(errText(e),'error');}
  });
}
function syncRoleInvitation(){
  const invite=state?.room?.status==='lobby'?state.me?.pending_role_key:null;
  const tag=invite?[state.room.id,state.me.id,invite].join(':'):null;
  let panel=document.getElementById('roleInviteOverlay');
  if(!invite){panel?.remove();return;}
  if(panel?.dataset.invite===tag)return;
  panel?.remove();
  const guide=state.me.pending_guide||{};
  panel=document.createElement('div');
  panel.id='roleInviteOverlay';panel.dataset.invite=tag;panel.className='bcp-guide-overlay';
  panel.innerHTML='<section class="bcp-guide-modal" role="dialog" aria-modal="true" aria-labelledby="roleInviteTitle"><small>ROLE INVITATION · WAITING</small><h2 id="roleInviteTitle">'+esc(ROLE_LABEL[invite]||invite)+'</h2><h3>'+esc(guide.title||'')+'</h3><p>'+esc(guide.summary||'')+'</p><ul>'+((guide.points||[]).map(x=>'<li>'+esc(x)+'</li>').join(''))+'</ul><small>ที่มา: '+esc(guide.source||'TCCC Basic Plan')+' · สำหรับใช้ภายในเท่านั้น</small><div class="guide-actions"><span>ต้องกดยืนยันก่อน Admin จะเห็นว่า Role นี้ได้รับแล้ว</span><button id="acceptRoleBtn" type="button" class="btn primary">ACCEPT ROLE · ยืนยันรับหน้าที่</button></div></section>';
  document.body.appendChild(panel);
  const btn=panel.querySelector('#acceptRoleBtn');
  btn.onclick=()=>withButtonBusy(btn,'CONFIRMING…',async()=>{
    try{
      await rpc('bcp_web_confirm_role',{p_room_id:state.room.id,p_session_token:session.token});
      panel.remove();toast('ยืนยันรับ Role แล้ว','success');await refresh();
    }catch(e){toast(errText(e),'error');await refresh();}
  });
}
async function toggleSoloTest(btn){
  const adminToken=session.adminToken||session.token;
  return withButtonBusy(btn,session.soloSessions?.length?'กำลังปิด Test…':'กำลังสร้าง 7 Role…',async()=>{
  try{
    if(session.soloSessions?.length){
      await rpc('bcp_web_disable_solo_test',{p_room_id:state.room.id,p_session_token:adminToken});
      session.soloSessions=null; session.adminToken=null; session.token=adminToken; saveSession(session);
      toast('ปิด Solo Test Mode แล้ว'); await refresh(); return;
    }
    const d=await rpc('bcp_web_enable_solo_test',{p_room_id:state.room.id,p_session_token:adminToken});
    session.adminToken=adminToken;
    session.soloSessions=d.sessions||[];
    session.token=adminToken;
    saveSession(session);
    toast('สร้าง Test Player ครบ 7 Role แล้ว','success');
    await refresh();
  }catch(e){toast(errText(e),'error');}
  });
}

function soloSwitcher(){
  if(!session.soloSessions?.length) return '';
  const current=session.soloSessions.find(x=>x.session_token===session.token);
  const adminSelected=!!session.adminToken&&session.token===session.adminToken;
  return '<div class="test-view-switch"><small>TEST VIEW</small><select id="soloRoleSwitcher" class="select solo-switcher"><option value="__ADMIN__" '+(adminSelected?'selected':'')+'>Admin Console · ไม่ใช่ Player</option>'+session.soloSessions.map(x=>'<option value="'+esc(x.role_key)+'" '+(current?.role_key===x.role_key?'selected':'')+'>'+esc(ROLE_LABEL[x.role_key])+'</option>').join('')+'</select></div>';
}
async function switchSoloRole(role){
  if(role==='__ADMIN__'){
    if(!session.adminToken)return;
    session.token=session.adminToken;
  }else{
    const s=session.soloSessions?.find(x=>x.role_key===role); if(!s)return;
    session.token=s.session_token;
  }
  saveSession(session);
  selectedCard=null;
  selectedChp=null;
  await refresh();
}

async function startGame(btn){
  const mins=+$('#roundMinutes').value,twist=+$('#twistMinutes').value;
  return withButtonBusy(btn,'กำลังเริ่ม Simulation…',async()=>{
    try{
      const adminToken=session.adminToken||session.token;
      await rpc('bcp_web_start_game',{p_room_id:state.room.id,p_session_token:adminToken,p_scenario_set:+$('#scenarioSet').value,p_starting_cash:+$('#startingCash').value,p_timer_seconds:mins*60,p_twist_at_remaining:twist*60});
      if(session.soloSessions?.length){
        const first=session.soloSessions.find(x=>x.role_key==='CMD')||session.soloSessions[0];
        session.token=first.session_token;
        saveSession(session);
      }
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}

function storyHtml(){
  const s=state.story||{};
  const canReadSiteBrief=Boolean(state.me?.role_key?.startsWith('CMT_'));

  const global=esc(s.big_story||'').replace(/\n/g,'<br>');
  const local=esc(canReadSiteBrief?s.site_story||'':'').replace(/\n/g,'<br>');
  const twist=esc([s.twist_story,(canReadSiteBrief?s.site_twist_story:null)].filter(Boolean).join('\n\n')).replace(/\n/g,'<br>');
  return '<section class="panel story" id="situationPanel" aria-label="Situation brief"><div class="section-heading"><div class="section-heading-label"><span class="section-step">01</span><div><span class="eyebrow">SITUATION / ROUND '+state.room.current_round+'</span><h2>Situation Brief</h2><p>อ่านข้อมูลที่ได้รับและหารือกับทีม ก่อนเลือกการ์ดตอบสนอง</p></div></div>'+(state.room.twist_revealed?'<span class="badge danger">CRISIS UPDATE</span>':'<span class="badge brief-tag">LIVE ROUND</span>')+'</div><div class="brief-grid '+((!canReadSiteBrief||!s.site_story)?'brief-grid-single':'')+'"><div class="story-block"><div class="story-label"><span class="story-dot global"></span><b>GLOBAL BRIEF</b><small>ข้อมูลที่ทุก Role เห็นร่วมกัน</small></div><p>'+global+'</p></div>'+(canReadSiteBrief&&s.site_story?'<div class="story-block site"><div class="story-label"><span class="story-dot site"></span><b>MY SITE BRIEF</b><small>ข้อมูลเฉพาะ Site ของคุณ</small></div><p>'+local+'</p></div>':'')+'</div>'+(s.twist_story||(canReadSiteBrief&&s.site_twist_story)?'<div class="story-block twist" role="status"><div class="story-label"><span class="story-dot twist"></span><b>CRISIS UPDATE</b><small>เงื่อนไขล่าสุด</small></div><p>'+twist+'</p></div>':'')+'</section>';
}
function statsHtml(){
  const ready=state.members.filter(m=>m.role_key&&m.ready_to_lock).length;
  const round=Number(state.room.current_round);
  const available=Number(state.room.cash_available??state.room.cash_remaining);
  const reserved=Number(state.room.cash_reserved??0);
  const committed=Number(state.room.cash_committed??state.room.cash_remaining);
  return '<div class="game-dashboard"><div class="dashboard-summary"><div class="dashboard-name"><span class="eyebrow">SIMULATION LIVE ROUND</span><h1>Round '+round+' <span>/ 4</span></h1><p>ROOM · '+esc(state.room.code)+'</p></div><div class="round-track" aria-label="Round '+round+' of 4">'+[1,2,3,4].map(n=>'<span class="round-node '+(n<round?'complete':n===round?'current':'')+'"></span>').join('')+'</div></div><div class="stats"><div class="stat-timer"><small><span class="metric-symbol">◷</span> TIME REMAINING</small><b id="clock">--:--</b></div><div class="stat-cash"><small>CASH AVAILABLE</small><b>฿'+money(available)+'</b><div class="cash-ledger"><span class="cash-reserved" title="กันวงเงินไว้สำหรับการ์ดที่วาง ยังไม่หักเงินจริง">RESERVED ฿'+money(reserved)+'</span><span class="cash-committed" title="เงินคงเหลือหลังจบรอบที่คิดคะแนนแล้ว">COMMITTED ฿'+money(committed)+'</span></div></div><div><small>BUSINESS CONTINUITY</small><b>'+Number(state.room.business_continuity)+'</b></div><div class="stat-ready"><small>TEAM READY</small><b>'+ready+'<span> / 7</span></b><div class="ready-meter"><i style="width:'+(ready/7*100)+'%"></i></div></div></div></div>';
}
function basicPlanRecordCards(records){
  if(!records.length)return '<p class="muted">ยังไม่มีข้อมูลที่ส่งจาก Role ที่คุณสามารถดูได้</p>';
  return records.map(r=>'<article class="bp-record"><header><b>'+esc(ROLE_LABEL[r.role_key]||r.role_key)+'</b><small>'+(r.round_no?'Round '+esc(r.round_no)+' · ':'')+(r.twist_reviewed?'หลัง Twist':'ก่อน Twist')+'</small></header><p><b>ระดับวิกฤต:</b> '+esc(r.crisis_level??'ยังประเมินไม่ได้')+'</p><p><b>สถานการณ์:</b> '+esc(r.situation)+'</p><p><b>ข้อเสนอ:</b> '+esc(r.proposed_response)+'</p><p><b>เหตุผลและการประสานงาน:</b> '+esc(r.rationale)+'</p></article>').join('');
}
function basicPlanHtml(){
  const role=state.me.role_key,records=state.basic_plan||[],own=records.find(r=>r.role_key===role),draft=basicPlanDraft||own||{},paused=!!state.room.paused_at,stale=own&&!!own.twist_reviewed!==!!state.room.twist_revealed;
  const guide=role==='CMD'?'รวบรวมข้อมูล 3 Site ประเมินผลกระทบและเสนอแนวทางต่อ CMC':role?.startsWith('CMC_')?'พิจารณาข้อเสนอ CMD ระบุข้อเสนอจาก Site และเงื่อนไขที่ต้องพิจารณาร่วมกัน':'ประเมินผลกระทบของ Site รายงาน CMD และเสนอการดำเนินงานที่จำเป็น';
  return '<section class="panel bp-panel" id="basicPlanPanel"><div class="panel-head"><div><span class="eyebrow">BASIC PLAN · DECISION RECORD</span><h2>บันทึกการประเมินและตัดสินใจ</h2><p>ฝึกการประเมินสถานการณ์ การรายงาน การตัดสินใจตามอำนาจ และการประสานงาน แยกจากคะแนน Action เดิม</p></div></div>'+ (role?'<div class="bp-form"><p>'+esc(guide)+'</p><label>ระดับวิกฤตตาม Basic Plan (ไม่ใช่ CHP Level)<select id="bpLevel" class="select" '+(paused?'disabled':'')+'><option value="">ยังประเมินไม่ได้ / ต้องการข้อมูล</option>'+[1,2,3].map(n=>'<option value="'+n+'" '+(String(draft.crisis_level??'')===String(n)?'selected':'')+'>Level '+n+'</option>').join('')+'</select></label><label>สถานการณ์และผลกระทบที่ทราบ<textarea id="bpSituation" maxlength="1200" rows="3" '+(paused?'disabled':'')+'>'+esc(draft.situation||'')+'</textarea></label><label>การตอบสนองหรือข้อเสนอ<textarea id="bpResponse" maxlength="1200" rows="3" '+(paused?'disabled':'')+'>'+esc(draft.proposed_response||'')+'</textarea></label><label>เหตุผล ข้อมูลที่ยังขาด และผู้ที่ต้องประสาน<textarea id="bpRationale" maxlength="1200" rows="3" '+(paused?'disabled':'')+'>'+esc(draft.rationale||'')+'</textarea></label><div class="bp-save-row"><small>'+(stale?'กรุณาทบทวนและส่งบันทึกใหม่หลัง Twist':own?'บันทึกแล้ว · แก้ไขได้จนกว่าจะล็อกรอบ':'ต้องส่งบันทึกก่อน Ready')+'</small><button id="bpSave" class="btn primary small" '+(paused?'disabled':'')+'>บันทึก Decision</button></div></div>':'<p class="muted">Facilitator สามารถติดตามบันทึกจากผู้เล่น โดยไม่ตัดสินใจแทน Role</p>')+'<div class="bp-records"><h3>บันทึกที่เกี่ยวข้อง</h3>'+basicPlanRecordCards(records)+'</div></section>';
}
function captureBasicPlanDraft(){
  if(!$('#bpSituation'))return;
  basicPlanDraft={crisis_level:$('#bpLevel').value||null,situation:$('#bpSituation').value,proposed_response:$('#bpResponse').value,rationale:$('#bpRationale').value};
}
async function saveBasicPlan(btn){
  captureBasicPlanDraft();
  const d=basicPlanDraft;if(!d)return;
  if([d.situation,d.proposed_response,d.rationale].some(v=>!v.trim()))return toast('กรอกสถานการณ์ ข้อเสนอ และเหตุผลให้ครบ','error');
  const roomId=state.room.id,round=state.room.current_round,twist=!!state.room.twist_revealed,scope=macroScope;
  return withButtonBusy(btn,'กำลังบันทึก…',async()=>{
    try{
      await rpc('bcp_web_record_basic_plan_v2',{p_room_id:roomId,p_session_token:session.token,p_round_no:round,p_crisis_level:d.crisis_level?Number(d.crisis_level):null,p_situation:d.situation,p_proposed_response:d.proposed_response,p_rationale:d.rationale,p_twist_reviewed:twist});
      if(scope===macroScope)basicPlanDraft=null;
      await refresh();
      toast('บันทึก Basic Plan แล้ว','success');
    }catch(e){toast(errText(e),'error');}
  });
}
function workflowHtml(){
  const placed=(state.placements||[]).filter(p=>!p.removed_at).length;
  return '<div class="basic-plan-prompt"><b>Basic Plan first</b><span>ประเมินเหตุและระดับวิกฤต → รายงาน CMD กลาง → เสนอ CMC ตามอำนาจ → ประสานแผนและติดตามผลก่อน Ready</span><small>CMC แยก Site เพื่อให้ข้อมูลและฝึกตัดสินใจ ไม่ใช่การประกาศใช้ BCP ระดับบริษัทโดยอิสระ</small></div><div class="workflow-guide" aria-label="ขั้นตอนการตัดสินใจ"><span class="flow-stage current"><b>01</b> Situation & Basic Plan</span><span class="flow-divider">›</span><span class="flow-stage '+(selectedChp?'current':'')+'"><b>02</b> Assess & select CHP</span><span class="flow-divider">›</span><span class="flow-stage '+(placed?'current':'')+'"><b>03</b> Coordinate response <small>'+placed+' ใบ</small></span><span class="flow-divider">›</span><span class="flow-stage">'+(state.me.ready_to_lock?'<span class="flow-check">✓</span>':'<b>04</b>')+' Ready to Lock</span></div>';
}

function decksHtml(){
  const placements=(state.placements||[]).filter(p=>!p.removed_at);
  const paused=!!state.room.paused_at;
  const mySite=roleSite(state.me.role_key);
  const visibleSites=mySite?[mySite]:['HO','PPD','NKL'];
  const bySite={HO:[],PPD:[],NKL:[]};
  placements.forEach(p=>(bySite[p.site]??=[]).push(p));
  return '<section class="panel decision" id="sharedTimeline"><div class="section-heading"><div class="section-heading-label"><span class="section-step">03</span><div><span class="eyebrow">SITE DECISION TIMELINE</span><h2>'+(mySite?mySite+' · Site Timeline':'Shared Timeline')+'</h2><p>ลากการ์ดไปยัง Site ที่ต้องการ หรือกด PLACE CARD · วางเพื่อกันเงิน ถอนแล้วคืน จบรอบจึงหักจริง</p></div></div><span class="badge response-count">'+placements.length+' ACTIONS</span></div><div class="site-columns">'+visibleSites.map(site=>{
    const groups={};
    bySite[site].forEach(p=>(groups[p.chp_code]??=[]).push(p));
    const groupHtml=Object.entries(groups).sort(([a],[b])=>chpSort(a,b)).map(([chp,cards])=>{
      cards.sort((a,b)=>a.position-b.position);
      const deckId=cards[0]?.deck_id;
      return '<div class="timeline-chp"><div class="timeline-chp-head"><b>'+esc(chp)+'</b><span>'+cards.length+' Actions</span></div><div class="timeline-cards" data-timeline-deck="'+deckId+'">'+cards.map((p,i)=>'<div class="placed-card" draggable="'+(!paused)+'" data-place="'+p.id+'" data-deck="'+p.deck_id+'"><span class="seq">'+(i+1)+'</span><div class="placed-card-copy"><b>'+esc(p.title)+'</b><small>'+esc(p.role)+' · ฿'+money(p.cash_cost)+'</small></div><div class="placed-controls"><button class="icon-btn" aria-label="เลื่อน Action ขึ้น" title="เลื่อนขึ้น" data-move="-1" data-place="'+p.id+'" data-deck="'+p.deck_id+'" '+((paused||i===0)?'disabled':'')+'>↑</button><button class="icon-btn" aria-label="เลื่อน Action ลง" title="เลื่อนลง" data-move="1" data-place="'+p.id+'" data-deck="'+p.deck_id+'" '+((paused||i===cards.length-1)?'disabled':'')+'>↓</button>'+(p.placed_by_member_id===state.me.id?'<button class="icon-btn" aria-label="นำการ์ดออกจาก Timeline" title="นำออก" data-remove-action="'+p.id+'" '+(paused?'disabled':'')+'>×</button>':'')+'</div></div>').join('')+'</div></div>';
    }).join('');
    const n=bySite[site].length;
    return '<div class="site-col timeline-site '+(roleSite(state.me.role_key)===site?'site-owned':'')+'"><div class="site-head"><span><span class="site-marker"></span><b>'+site+'</b></span><span class="site-count">'+n+' ACTIONS</span></div><div class="site-dropzone" role="region" aria-label="Drop Action at '+site+'" data-site-drop="'+site+'">'+(groupHtml||'<div class="empty site-empty"><div class="empty-drop-icon">＋</div><b>วางการ์ดที่ '+site+'</b><small>ลากการ์ดมาที่นี่</small></div>')+'</div></div>';
  }).join('')+'</div><div class="decision-footer"><span class="decision-hint-dot"></span>'+(mySite?'แสดงเฉพาะ Action ของ '+mySite+' · ต้องประสาน Site อื่นด้วยการสื่อสาร':'ลำดับการ์ดภายใน CHP เดียวกันมีผลต่อคะแนน')+'</div></section>';
}

function handHtml(){
  const hand=state.hand||[];
  const paused=!!state.room.paused_at;
  const role=state.me.role_key;

  if(!role){
    const solo=!!session?.soloSessions?.length;
    return '<section class="panel hand hand-locked"><div class="panel-head"><div><span class="eyebrow">ADMIN / FACILITATOR</span><h2>Live Game Control</h2><p>Admin เป็นคนที่ 8 อยู่ในเกมเพื่อควบคุมสถานการณ์ ไม่ถูกนับเป็น 7 Player Roles และไม่ต้องกด Ready</p></div></div><div class="hand-empty-state"><span>ADMIN ONLINE</span><b>Admin เข้าสู่ Simulation แล้ว</b><small>'+(solo?'สลับ TEST VIEW เพื่อทดสอบ Action ของแต่ละ Role':'ผู้เล่น 7 Role ใช้การ์ดของตนเอง · Admin ใช้แผงควบคุมด้านข้างหรือ Central Display')+'</small></div></section>';
  }

  const chps=ownedChps();
  const deckSwitch='<div class="deck-library-label"><b>SELECT CHP DECK</b><small>สลับ CHP ได้ทันที</small></div><div class="private-deck-grid" role="group" aria-label="CHP Decks ของผู้เล่น">'+chps.map(chp=>{
    const active=selectedChp===chp;
    const label=chpMeta(chp);
    return '<div class="private-deck-wrapper"><button type="button" class="private-deck-card '+(active?'active':'')+'" data-private-chp="'+esc(chp)+'" aria-pressed="'+active+'" title="'+esc(chp+' — '+label.full)+'" aria-label="'+esc(chp+' '+label.short+' — '+label.full)+'"><span class="deck-emblem" aria-hidden="true">◈</span><b>'+esc(chp)+'</b><span class="deck-name">'+esc(label.short)+'</span><span class="deck-action-count">'+new Set(hand.filter(c=>c.chp_code===chp).map(c=>c.macro_id||c.card_key)).size+' Macro</span></button><button type="button" class="deck-info-btn" data-chp-info="'+esc(chp)+'" aria-label="Guide '+esc(chp)+'">ⓘ</button></div>';
  }).join('')+'</div>';
  const header='<div class="section-heading"><div class="section-heading-label"><span class="section-step">02</span><div><span class="eyebrow">PRIVATE ACTION LIBRARY</span><h2>My CHP Decks</h2><p>'+esc(ROLE_LABEL[role])+' · '+new Set(hand.map(c=>c.macro_id||c.card_key)).size+' Macro ใน Role นี้</p></div></div><span class="badge privacy-badge">PRIVATE</span></div>';
  if(!selectedChp){
    return '<section class="panel hand private-decks" id="privateDeck">'+header+deckSwitch+'<div class="hand-empty-state compact"><span>STEP 02</span><b>เลือก CHP Deck เพื่อเปิด Action Cards</b><small>เลือก Deck ด้านบนเพื่อดู Action Cards</small></div></section>';
  }

  const cards=hand.filter(c=>c.chp_code===selectedChp);
  const active=(state.placements||[]).filter(p=>!p.removed_at);
  const cardHtml=card=>{
    const targets=validTargetSites(card,role);
    const usedSites=new Set(active.filter(p=>p.card_key===card.card_key).map(p=>p.site));
    const available=targets.filter(site=>!usedSites.has(site));
    const fullyUsed=available.length===0;
    const actionLabel=available.length>1?'SELECT SITE':'PLACE CARD';
    const placementNote=targets.length>1&&usedSites.size?'<small class="card-placement-note">USED IN: '+[...usedSites].join(', ')+'</small>':'';
    return '<article class="action-card '+(fullyUsed?'used':'')+(paused?' paused':'')+(selectedCard===card.card_key?' selected':'')+'" draggable="'+(!fullyUsed&&!paused)+'" data-card="'+esc(card.card_key)+'"><div class="card-top"><span>'+esc(card.chp_code)+'</span><strong>฿'+money(card.cash_cost)+'</strong></div><h3>'+esc(card.title)+'</h3><p>'+esc(card.detail).replace(/\n/g,'<br>')+'</p><footer><span>'+esc(card.role)+'</span><div class="card-actions">'+placementNote+(fullyUsed?'<span class="used-label">USED</span>':'<button class="card-place-btn" data-quick-place="'+esc(card.card_key)+'" '+(paused?'disabled':'')+'>'+actionLabel+'</button>')+'</div></footer></article>';
  };

  const macroGrid=list=>{
    const groups=new Map();
    for(const c of list){const key=c.macro_id||c.card_key;if(!groups.has(key))groups.set(key,[]);groups.get(key).push(c);}
    return [...groups.entries()].map(([id,children])=>{
      const ordered=children.slice().sort((a,b)=>Number(a.action_no)-Number(b.action_no));
      const available=ordered.filter(c=>availableSitesForCard(c).length>0);
      const selected=ordered.filter(c=>checkedMacroChildren.has(c.card_key)&&availableSitesForCard(c).length>0);
      const displayTitle=ordered[0].macro_title||ordered[0].title;
      const total=selected.reduce((sum,c)=>sum+Number(c.cash_cost||0),0);
      return '<details class="macro-group" data-macro-group="'+esc(id)+'" '+(expandedMacros.has(id)?'open':'')+'><summary><span class="macro-meta">'+esc(id)+' · '+esc(ordered[0].chp_code)+'</span><strong>'+esc(displayTitle)+'</strong><small>'+ordered.length+' ขั้นตอน · '+available.length+' ยังเลือกได้</small></summary><div class="macro-detail"><p>เลือกเฉพาะขั้นตอนที่จำเป็นกับสถานการณ์จริง ตรวจลำดับและค่าใช้จ่ายก่อนส่ง การเลือก Macro ไม่ได้ให้เครดิตขั้นตอนที่ไม่ได้เลือก</p><div class="macro-child-grid">'+ordered.map(c=>'<div class="macro-child"><label class="macro-check"><input type="checkbox" data-macro-child="'+esc(c.card_key)+'" '+(checkedMacroChildren.has(c.card_key)&&availableSitesForCard(c).length?'checked':'')+' '+(paused||!availableSitesForCard(c).length?'disabled':'')+'><span>เลือกขั้นตอน '+esc(c.action_no??'')+'</span></label>'+cardHtml(c)+'</div>').join('')+'</div><div class="macro-submit"><span data-macro-total="'+esc(id)+'">เลือก '+selected.length+' รายการ · ฿'+money(total)+'</span><button type="button" class="btn primary small" data-macro-apply="'+esc(id)+'" '+(paused||!selected.length?'disabled':'')+'>ดำเนินการตามที่เลือก</button></div></div></details>';
    }).join('');
  };
  let body='';
  if(role==='CMD'){
    const ho=cards.filter(c=>cardSiteType(c)==='HO');
    const fac=cards.filter(c=>cardSiteType(c)==='Factory');
    body=(ho.length?'<div class="private-card-section"><div class="private-card-section-title">HO CARDS</div><div class="hand-grid">'+macroGrid(ho)+'</div></div>':'')+
         (fac.length?'<div class="private-card-section"><div class="private-card-section-title">FACTORY CARDS · PPD / NKL</div><div class="hand-grid">'+macroGrid(fac)+'</div></div>':'');
  }else{
    body='<div class="hand-grid">'+macroGrid(cards)+'</div>';
  }

  return '<section class="panel hand private-decks cards-reveal" id="privateDeck">'+header+deckSwitch+'<div class="deck-detail"><div class="deck-detail-head"><div><span class="eyebrow">ACTIVE DECK</span><h3>'+esc(selectedChp)+' · '+esc(chpMeta(selectedChp).short)+'</h3><p class="chp-official-name">'+esc(chpMeta(selectedChp).full)+'</p><p>เลือก Macro Action และเลือกเฉพาะขั้นตอนย่อยที่จำเป็น</p></div><span class="deck-active-indicator">ACTIVE</span></div>'+body+'</div></section>';
}

function teamHtml(){
  const members=state.members.filter(m=>m.role_key);
  const facilitator=state.members.find(m=>m.is_admin&&!m.role_key&&!m.is_bot);
  const facilitatorLabel=facilitator?'<div class="member admin-member"><span class="presence '+(facilitator.online?'online':'offline')+'"></span><div><b>ADMIN / FACILITATOR</b><small>'+esc(facilitator.display_name)+' · คนที่ 8 · ไม่ต้อง Ready</small></div><span class="ready-text">'+(facilitator.online?'ONLINE':'OFFLINE')+'</span></div>':'';
  const waiting=state.members.filter(m=>!m.role_key&&!m.is_bot);
  const admin=hasAdminControl();
  const currentAdmin=state.members.find(m=>m.is_admin&&!m.is_bot);
  const offlineAdmin=currentAdmin&&!currentAdmin.online?currentAdmin:null;
  const canClaimAdmin=!admin&&(!currentAdmin||offlineAdmin);
  const adminOverride=admin?'<div class="admin-override"><div class="override-head"><b>ADMIN OVERRIDE</b><span>HUMAN & SOLO TEST</span></div><p>'+((Number(state.room.scenario_set)===3&&Number(state.room.current_round)===3)?'ARV-29 R3: เปิดเหตุยกระดับ CHP-12 Level 3 เฉพาะเมื่อยืนยันว่าวัตถุดิบสำคัญหมดและไม่มีทางเลือกที่ผ่านเกณฑ์ · รอบนี้ไม่เปิด Twist อัตโนมัติ':'ควบคุมการเปิด Twist และบังคับจบรอบแม้ผู้เล่นยังไม่ Ready')+'</p><button id="adminTwistBtn" type="button" class="btn small ghost full">REVEAL TWIST NOW</button><button id="adminReadyAllBtn" type="button" class="btn small primary full">ALL READY · END ROUND</button><button id="adminFinishBtn" type="button" class="btn small danger-btn full">FORCE FINISH GAME</button><small>คำนวณจาก Action ที่วางจริง · บันทึกคำสั่งของ Admin</small></div>':'';
  const adminPanel=admin?'<div class="admin-panel"><b>ADMIN CONTROLS</b><div class="admin-actions">'+
    '<button id="pauseBtn" class="btn small">'+(state.room.paused_at?'▶ Resume':'Ⅱ Pause')+'</button>'+
    '<button id="extendBtn" class="btn small">+1 min</button>'+
    '<button id="lateJoinBtn" class="btn small">OPEN JOIN · 5 MIN</button>'+
    '<button id="closeRoomBtn" class="btn small danger-btn">CLOSE ROOM</button></div>'+
    (waiting.length?'<div class="recovery-box"><small>ROLE RECOVERY</small><select id="recoveryMember" class="select">'+waiting.map(m=>'<option value="'+m.id+'">'+esc(m.display_name)+'</option>').join('')+'</select><select id="recoveryRole" class="select">'+ROLES.map(r=>'<option value="'+r+'">'+esc(ROLE_LABEL[r])+'</option>').join('')+'</select><button id="recoverRoleBtn" class="btn small">REASSIGN ROLE</button></div>':'')+
    '</div>':canClaimAdmin?'<div class="admin-panel"><b>ADMIN RECOVERY</b><p class="muted small-text">'+(offlineAdmin?'หาก Admin เดิม Offline เกิน 90 วินาที ผู้เล่นที่ Online สามารถรับสิทธิ์ควบคุมห้องแทนได้':'ห้องนี้ไม่มี Admin ที่ใช้งานอยู่ ผู้เล่นที่ Online สามารถรับสิทธิ์ควบคุมห้องแทนได้')+'</p><button id="claimAdminBtn" class="btn full">TAKE ADMIN CONTROL</button></div>':'';
  const readyControl=state.me.role_key?'<button id="readyBtn" class="btn '+(state.me.ready_to_lock?'success':'primary')+' full" '+(state.room.paused_at?'disabled':'')+'>'+(state.me.ready_to_lock?'✓ READY · UNDO':'READY TO LOCK')+'</button><p class="muted small-text">ระบบจะจบรอบเมื่อ Ready ครบ 7 Role และเปิด Twist ที่จำเป็นแล้ว · ถ้ามี Action/Twist เปลี่ยนระบบจะ Reset Ready ของทีม</p>':'<div class="admin-console-note"><b>Admin Console</b><span>Admin ไม่ถูกนับเป็นผู้เล่นทั้ง 7 Role และไม่ต้องกด Ready</span></div>';
  return '<aside class="panel team-panel"><div class="panel-head"><div><h3>TEAM STATUS</h3><p>'+esc(ROLE_LABEL[state.me.role_key]||(admin?'Admin Console':''))+'</p></div></div>'+readyControl+adminOverride+'<div class="team-divider"><span>TEAM MEMBERS</span><span>'+members.filter(m=>m.ready_to_lock).length+'/7 READY</span></div><div class="member-list">'+facilitatorLabel+members.map(m=>'<div class="member"><span class="presence '+(m.is_bot?'bot':m.online?'online':'offline')+(m.ready_to_lock?' ready':'')+'"></span><div><b>'+esc(ROLE_LABEL[m.role_key])+'</b><small>'+esc(m.display_name)+(m.is_bot?' · TEST ROLE':'')+'</small></div><span class="ready-text">'+(m.ready_to_lock?'READY':m.is_bot?'TEST':m.online?'ONLINE':'OFFLINE')+'</span></div>').join('')+'</div>'+adminPanel+'</aside>';
}
function finishActionDrag(){
  draggingAction=false;
  if(pendingGameRender){
    pendingGameRender=false;
    requestAnimationFrame(()=>render());
  }
}
function game(){
  document.getElementById('roleInviteOverlay')?.remove();
  const viewLabel=state.me.role_key?ROLE_LABEL[state.me.role_key]:(hasAdminControl()?'ADMIN CONSOLE':'Waiting Role');
  const extra=soloSwitcher()+'<span class="role-pill">'+esc(viewLabel)+'</span><button id="leaveBtn" class="btn small ghost">EXIT</button>';
  const gameKey=[state.room.id,state.room.current_round,state.me.role_key,hasAdminControl(),!!state.room.paused_at,(state.round_results||[]).length].join('|');
  if(renderedGameKey===gameKey&&draggingAction){
    pendingGameRender=true;
    return;
  }
  const gameMarkup='<main class="page">'+consequenceHtml()+statsHtml()+(state.room.paused_at?'<div class="pause-banner"><b>GAME PAUSED</b><span>Timer และการเปลี่ยน Decision ถูกหยุดชั่วคราว — Admin Resume เพื่อเล่นต่อ</span></div>':'')+'<div class="game-layout"><div class="main-stack">'+workflowHtml()+storyHtml()+basicPlanHtml()+'<div class="play-workspace"><div class="play-hand-col">'+handHtml()+'</div><div class="play-timeline-col">'+decksHtml()+'</div></div></div>'+teamHtml()+'</div></main>';
  const sameRound=renderedGameKey===gameKey&&!!document.querySelector('#app .game-layout');
  if(sameRound){
    const holder=document.createElement('div');
    holder.innerHTML=gameMarkup;
    const beforeY=window.scrollY;
    for(const selector of ['.stat-cash','.game-dashboard .stats>div:nth-child(3)','.stat-ready','.workflow-guide','#situationPanel','#basicPlanPanel','#privateDeck','#sharedTimeline','.team-panel']){
      const old=document.querySelector(selector),next=holder.querySelector(selector);
      if(!old||!next||old.outerHTML===next.outerHTML)continue;
      const selectors=selector==='#sharedTimeline'?['.site-columns','[data-site-drop]']:['.member-list'];
      const positions=selectors.flatMap(q=>[...old.querySelectorAll(q)].map((el,i)=>({q,i,site:el.dataset.siteDrop,top:el.scrollTop,left:el.scrollLeft})));
      old.replaceWith(next);
      for(const pos of positions){
        const entries=[...next.querySelectorAll(pos.q)];
        const target=pos.site?entries.find(x=>x.dataset.siteDrop===pos.site):entries[pos.i];
        if(target){target.scrollTop=pos.top;target.scrollLeft=pos.left;}
      }
    }
    if(Math.abs(window.scrollY-beforeY)>2)window.scrollTo(0,beforeY);
  }else{
    shell(gameMarkup,extra);
    renderedGameKey=gameKey;
  }

  $('#leaveBtn').onclick=e=>leave(e.currentTarget);
  const consequenceDone=$('#consequenceDone');
  if(consequenceDone)consequenceDone.onclick=()=>{const r=(state.round_results||[]).at(-1);if(r)sessionStorage.setItem(consequenceKey(r.round_no),'1');game();};
  if($('#soloRoleSwitcher')) $('#soloRoleSwitcher').onchange=e=>switchSoloRole(e.target.value);
  if($('#readyBtn')) $('#readyBtn').onclick=e=>toggleReady(e.currentTarget);
  if($('#bpSave')) $('#bpSave').onclick=e=>saveBasicPlan(e.currentTarget);
  ['bpLevel','bpSituation','bpResponse','bpRationale'].forEach(id=>{const el=document.getElementById(id);if(el)el.oninput=captureBasicPlanDraft;});
  if($('#adminTwistBtn')) $('#adminTwistBtn').onclick=e=>adminManualTwist(e.currentTarget);
  if($('#adminReadyAllBtn')) $('#adminReadyAllBtn').onclick=e=>adminForceRound(e.currentTarget,false);
  if($('#adminFinishBtn')) $('#adminFinishBtn').onclick=e=>adminForceRound(e.currentTarget,true);
  if($('#claimAdminBtn')) $('#claimAdminBtn').onclick=e=>claimAdmin(e.currentTarget);
  if($('#pauseBtn')) $('#pauseBtn').onclick=e=>togglePause(e.currentTarget);
  if($('#extendBtn')) $('#extendBtn').onclick=e=>extendRound(e.currentTarget);
  if($('#lateJoinBtn')) $('#lateJoinBtn').onclick=e=>openLateJoin(e.currentTarget);
  if($('#closeRoomBtn')) $('#closeRoomBtn').onclick=e=>closeRoomNow(e.currentTarget);
  if($('#recoverRoleBtn')) $('#recoverRoleBtn').onclick=e=>recoverRole(e.currentTarget);

  $$('[data-private-chp]').forEach(b=>b.onclick=()=>{
    selectedChp=b.dataset.privateChp;
    selectedCard=null;
    game();
    requestAnimationFrame(()=>document.querySelector('.deck-detail')?.scrollIntoView({behavior:'smooth',block:'nearest'}));
  });
  $$('[data-chp-info]').forEach(b=>b.onclick=e=>{e.stopPropagation();showChpGuide(b.dataset.chpInfo,b);});
  if($('#backToDecks')) $('#backToDecks').onclick=()=>{selectedChp=null;selectedCard=null;game();};

  $$('[data-remove-action]').forEach(b=>b.onclick=e=>{e.stopPropagation();removeAction(b.dataset.removeAction,e.currentTarget);});
  $$('[data-move]').forEach(b=>b.onclick=e=>{e.stopPropagation();movePlacement(b.dataset.deck,b.dataset.place,+b.dataset.move,e.currentTarget);});

  $$('[data-card]').forEach(c=>{
    c.onclick=e=>{
      if(e.target.closest('button')||state.room.paused_at||c.classList.contains('used'))return;
      selectedCard=c.dataset.card;
      $$('.action-card').forEach(x=>x.classList.toggle('selected',x===c));
    };
    c.oncontextmenu=e=>{
      e.preventDefault();
      if(state.room.paused_at||c.classList.contains('used'))return;
      quickPlaceCard(c.dataset.card,null,e.clientX,e.clientY);
    };
    c.ondragstart=e=>{
      if(state.room.paused_at||c.classList.contains('used')){e.preventDefault();return;}
      selectedCard=c.dataset.card;
      draggingAction=true;
      e.dataTransfer.effectAllowed='copy';
      e.dataTransfer.setData('application/x-bcp-card',c.dataset.card);
    };
    c.ondragend=finishActionDrag;
  });

  $('[data-macro-group]').forEach(el=>el.ontoggle=()=>{el.open?expandedMacros.add(el.dataset.macroGroup):expandedMacros.delete(el.dataset.macroGroup);});
  $('[data-macro-child]').forEach(el=>el.onchange=()=>{
    if(el.checked)checkedMacroChildren.add(el.dataset.macroChild);else checkedMacroChildren.delete(el.dataset.macroChild);
    const group=el.closest('[data-macro-group]');
    const chosen=$('[data-macro-child]:checked',group).map(x=>cardByKey(x.dataset.macroChild)).filter(Boolean);
    const total=chosen.reduce((n,c)=>n+Number(c.cash_cost||0),0);
    const label=$('[data-macro-total]',group),button=$('[data-macro-apply]',group);
    if(label)label.textContent='เลือก '+chosen.length+' รายการ · ฿'+money(total);
    if(button)button.disabled=!chosen.length||!!state.room.paused_at;
  });
  $('[data-macro-apply]').forEach(btn=>btn.onclick=()=>applyMacro(btn));
  $('[data-quick-place]').forEach(b=>b.onclick=e=>{
    e.stopPropagation();
    quickPlaceCard(b.dataset.quickPlace,e.currentTarget);
  });

  $$('.placed-card').forEach(c=>{
    c.ondragstart=e=>{
      e.stopPropagation();
      draggingAction=true;
      e.dataTransfer.effectAllowed='move';
      e.dataTransfer.setData('application/x-bcp-placement',JSON.stringify({id:c.dataset.place,deck:c.dataset.deck}));
    };
    c.ondragend=finishActionDrag;
    c.ondragover=e=>e.preventDefault();
    c.ondrop=e=>{
      const raw=e.dataTransfer.getData('application/x-bcp-placement');
      if(raw){
        e.preventDefault();
        e.stopPropagation();
        try{
          const from=JSON.parse(raw);
          if(from.deck===c.dataset.deck)reorderPlacement(from.deck,from.id,c.dataset.place);
        }catch{}
        return;
      }
      // Dropping a NEW Action onto an existing row must still place it at that Site.
      // Previously stopPropagation() swallowed the drop whenever a Site had cards.
      const key=e.dataTransfer.getData('application/x-bcp-card')||selectedCard;
      const site=c.closest('[data-site-drop]')?.dataset.siteDrop;
      const card=cardByKey(key);
      if(card&&site&&validTargetSites(card).includes(site)){
        e.preventDefault();
        e.stopPropagation();
        placeCard(key,site,null);
      }
    };
  });

  $$('[data-site-drop]').forEach(zone=>{
    zone.ondragover=e=>{
      const types=[...e.dataTransfer.types];
      if(!types.includes('application/x-bcp-card'))return;
      const card=cardByKey(e.dataTransfer.getData('application/x-bcp-card')||selectedCard);
      if(!card||!validTargetSites(card).includes(zone.dataset.siteDrop))return;
      e.preventDefault();
      zone.classList.add('dragover');
    };
    zone.ondragleave=e=>{if(!e.relatedTarget||!zone.contains(e.relatedTarget))zone.classList.remove('dragover');};
    zone.ondrop=e=>{
      e.preventDefault();
      zone.classList.remove('dragover');
      const cardKey=e.dataTransfer.getData('application/x-bcp-card')||selectedCard;
      const card=cardByKey(cardKey);
      if(!card||!validTargetSites(card).includes(zone.dataset.siteDrop)){
        toast('Action นี้ใช้กับ Site นี้ไม่ได้','error');
        return;
      }
      placeCard(cardKey,zone.dataset.siteDrop,null);
    };
  });

  if(!sameRound||!clockTimer)startClock();

}

function availableSitesForCard(card){
  const active=(state.placements||[]).filter(p=>!p.removed_at&&p.card_key===card.card_key);
  const used=new Set(active.map(p=>p.site));
  return validTargetSites(card).filter(site=>!used.has(site));
}

function quickPlaceCard(cardKey,btn,x=null,y=null){
  const card=cardByKey(cardKey);
  if(!card)return;
  const sites=availableSitesForCard(card);
  if(!sites.length)return toast('Action นี้ถูกใช้ครบ Site ที่เกี่ยวข้องแล้ว','error');
  if(sites.length===1)return placeCard(cardKey,sites[0],btn);
  openSitePicker(cardKey,sites,btn,x,y);
}

function openSitePicker(cardKey,sites,anchor,x=null,y=null,onSite=null){
  document.querySelector('.site-choice-menu')?.remove();
  const menu=document.createElement('div');
  menu.className='site-choice-menu';
  menu.innerHTML='<small>วางการ์ดที่ Site</small>'+sites.map(site=>'<button data-site-choice="'+site+'">'+site+'</button>').join('');
  document.body.appendChild(menu);

  if(x!==null&&y!==null){
    menu.style.left=Math.min(x,window.innerWidth-150)+'px';
    menu.style.top=Math.min(y,window.innerHeight-120)+'px';
  }else if(anchor){
    const r=anchor.getBoundingClientRect();
    menu.style.left=Math.min(r.left,window.innerWidth-150)+'px';
    menu.style.top=Math.min(r.bottom+6,window.innerHeight-120)+'px';
  }

  const close=()=>menu.remove();
  $$('[data-site-choice]',menu).forEach(b=>b.onclick=()=>{
    const site=b.dataset.siteChoice;
    close();
    if(onSite)onSite(site);else placeCard(cardKey,site,anchor);
  });
  setTimeout(()=>document.addEventListener('pointerdown',function away(e){
    if(!menu.contains(e.target)){close();document.removeEventListener('pointerdown',away);}
  }),0);
}

async function applyMacro(btn){
  if(!state||state.room.paused_at)return;
  const scope=macroScope,group=btn.closest('[data-macro-group]'),id=btn.dataset.macroApply;
  const chosen=$('[data-macro-child]:checked',group).map(x=>cardByKey(x.dataset.macroChild)).filter(Boolean);
  if(!chosen.length)return;
  if(chosen.some(c=>c.macro_id!==id))return toast('กรุณาเลือกขั้นตอนใน Macro เดียวกัน','error');
  const sites=availableSitesForCard(chosen[0]).filter(site=>chosen.every(c=>availableSitesForCard(c).includes(site)));
  if(!sites.length)return toast('ขั้นตอนที่เลือกไม่มี Site ที่ใช้ได้ร่วมกัน','error');
  const total=chosen.reduce((sum,c)=>sum+Number(c.cash_cost||0),0);
  const apply=site=>{
    if(scope!==macroScope||!state||state.room.paused_at)return toast('รอบหรือ Role เปลี่ยนแล้ว กรุณาเลือกใหม่','warning');
    if(!confirm('ดำเนินการ '+chosen.length+' ขั้นตอนที่ '+site+' ตามลำดับที่แสดง?\nCash ที่กันไว้ ฿'+money(total)))return;
    return withButtonBusy(btn,'กำลังส่ง…',async()=>{
      try{
        await rpc('bcp_web_play_macro_v2',{p_room_id:state.room.id,p_session_token:session.token,p_site:site,p_macro_id:id,p_card_keys:chosen.map(c=>c.card_key)});
        chosen.forEach(c=>checkedMacroChildren.delete(c.card_key));
        await refresh();
        toast('วาง Action ที่เลือกแล้ว · กัน Cash ตามขั้นตอนจริง','success');
      }catch(e){toast(errText(e),'error');}
    });
  };
  if(sites.length===1)apply(sites[0]);else openSitePicker(null,sites,btn,null,null,apply);
}
async function placeCard(cardKey,site,btn){
  if(!cardKey||!site)return;
  const zone=document.querySelector('[data-site-drop="'+CSS.escape(site)+'"]');
  zone?.classList.add('is-working');

  return withButtonBusy(btn,'กำลังวาง…',async()=>{
    try{
      await rpc('bcp_web_play_action_direct',{
        p_room_id:state.room.id,
        p_session_token:session.token,
        p_site:site,
        p_card_key:cardKey
      });
      selectedCard=null;
      await refresh();
      toast('กันวงเงินชั่วคราวแล้ว · ถอนการ์ดก่อนจบรอบได้','success');
      requestAnimationFrame(()=>{
        const el=document.querySelector('[data-site-drop="'+CSS.escape(site)+'"]');
        el?.classList.add('just-updated');
        setTimeout(()=>el?.classList.remove('just-updated'),650);
      });
    }catch(e){toast(errText(e),'error');}
    finally{zone?.classList.remove('is-working');}
  });
}

async function removeAction(id,btn){
  return withButtonBusy(btn,'…',async()=>{
    try{
      await rpc('bcp_web_remove_action',{p_room_id:state.room.id,p_session_token:session.token,p_placement_id:id});
      await refresh();
      toast('ถอนการ์ดแล้ว · คืนวงเงินที่กันไว้','success');
    }catch(e){toast(errText(e),'error');}
  });
}

async function movePlacement(deckId,placementId,delta,btn){
  const cards=(state.placements||[]).filter(p=>p.deck_id===deckId&&!p.removed_at).sort((a,b)=>a.position-b.position);
  const i=cards.findIndex(p=>p.id===placementId),j=i+delta;
  if(i<0||j<0||j>=cards.length)return;
  [cards[i],cards[j]]=[cards[j],cards[i]];

  return withButtonBusy(btn,'…',async()=>{
    try{
      await rpc('bcp_web_reorder_deck',{p_room_id:state.room.id,p_session_token:session.token,p_deck_id:deckId,p_placement_ids:cards.map(x=>x.id)});
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}

async function reorderPlacement(deckId,fromId,targetId){
  const cards=(state.placements||[]).filter(p=>p.deck_id===deckId&&!p.removed_at).sort((a,b)=>a.position-b.position);
  const from=cards.findIndex(p=>p.id===fromId),to=cards.findIndex(p=>p.id===targetId);
  if(from<0||to<0||from===to)return;
  const [item]=cards.splice(from,1);
  cards.splice(to,0,item);

  try{
    await rpc('bcp_web_reorder_deck',{p_room_id:state.room.id,p_session_token:session.token,p_deck_id:deckId,p_placement_ids:cards.map(x=>x.id)});
    await refresh();
  }catch(e){toast(errText(e),'error');}
}

async function claimAdmin(btn){
  return withButtonBusy(btn,'กำลังรับสิทธิ์…',async()=>{
    try{
      await rpc('bcp_web_claim_admin',{p_room_id:state.room.id,p_session_token:session.token});
      toast('รับสิทธิ์ Admin แล้ว','success');
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}
async function closeRoomNow(btn){
  if(!confirm('ปิดห้องถาวร? หลังปิดจะไม่มีใคร Join กลับด้วย Room Code นี้ได้'))return;
  return withButtonBusy(btn,'กำลังปิด…',async()=>{
    try{await rpc('bcp_web_close_room',{p_room_id:state.room.id,p_session_token:adminToken(),p_reason:'admin_closed'});await refresh();}
    catch(e){toast(errText(e),'error');}
  });
}
async function togglePause(btn){
  return withButtonBusy(btn,state.room.paused_at?'กำลัง Resume…':'กำลัง Pause…',async()=>{
    try{await rpc(state.room.paused_at?'bcp_web_resume_game':'bcp_web_pause_game',{p_room_id:state.room.id,p_session_token:adminToken()});await refresh();}
    catch(e){toast(errText(e),'error');}
  });
}
async function extendRound(btn){
  return withButtonBusy(btn,'กำลังเพิ่มเวลา…',async()=>{
    try{
      await rpc('bcp_web_extend_round',{p_room_id:state.room.id,p_session_token:adminToken(),p_seconds:60});
      toast('เพิ่มเวลา 1 นาที','success');
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}
async function openLateJoin(btn){
  return withButtonBusy(btn,'กำลังเปิดรับผู้เล่น…',async()=>{
    try{
      await rpc('bcp_web_open_late_join',{p_room_id:state.room.id,p_session_token:adminToken(),p_minutes:5});
      toast('เปิดรับผู้เล่นทดแทนอีก 5 นาที','success');
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}
async function recoverRole(btn){
  const member=$('#recoveryMember')?.value,role=$('#recoveryRole')?.value;
  if(!member||!role)return;
  return withButtonBusy(btn,'กำลังส่งต่อ…',async()=>{
    try{
      await rpc('bcp_web_reassign_role',{p_room_id:state.room.id,p_session_token:adminToken(),p_member_id:member,p_role_key:role});
      toast('ส่งต่อ Role สำเร็จ','success');
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}
async function adminManualTwist(btn){
  if(!hasAdminControl())return toast('เฉพาะ Admin เท่านั้น','error');
  return withButtonBusy(btn,'REVEALING…',async()=>{
    try{
      const r=await rpc('bcp_web_admin_override',{p_room_id:state.room.id,p_session_token:adminToken(),p_action:'reveal_twist'});
      toast(r?.reason==='NO_TWIST_THIS_ROUND'?'รอบนี้ไม่มี Twist':r?.already?'Twist เปิดอยู่แล้ว':'เปิด Twist แล้ว ผู้เล่นสามารถปรับ Action ได้','success');
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}
async function adminForceRound(btn,finishGame){
  if(!hasAdminControl())return toast('เฉพาะ Admin เท่านั้น','error');
  const round=Number(state.room.current_round);
  const ready=state.members.filter(x=>x.role_key&&x.ready_to_lock).length;
  const msg=[
    finishGame?'ยุติ Simulation ตอนนี้ (Round '+round+')?':'สั่ง All Ready และจบ Round '+round+'?',
    'READY ปัจจุบัน '+ready+'/7 — Admin จะตั้งทุก Role เป็น READY',
    'คิดคะแนนจาก Action ที่วางจริง ไม่เพิ่มการ์ดให้ผู้เล่น',
    'หากมี Twist ที่ยังไม่เปิด จะเปิดก่อนคิดคะแนนทันที',
    finishGame?'จบรอบนี้แล้วเปิด Debrief โดยไม่เล่นรอบที่เหลือ':'จบรอบนี้และไปรอบถัดไป',
    'การดำเนินการนี้ย้อนกลับไม่ได้'
  ].join('\n');
  if(!confirm(msg))return;
  if(finishGame&&prompt('พิมพ์ FINISH เพื่อยืนยันจบเกม')!=='FINISH')return;
  return withButtonBusy(btn,finishGame?'FINISHING…':'LOCKING…',async()=>{
    try{
      const result=await rpc('bcp_web_admin_override',{
        p_room_id:state.room.id,p_session_token:adminToken(),p_action:finishGame?'finish_game':'end_round'
      });
      if(result?.all_ready)toast(finishGame?'Simulation จบแล้ว':'Admin All Ready 7/7 · Round '+round+' จบแล้ว','success');
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}
async function toggleReady(btn){
  const wantsReady=!state.me.ready_to_lock;
  return withButtonBusy(btn,wantsReady?'กำลัง Ready…':'กำลังยกเลิก…',async()=>{
    try{
      const result=await rpc('bcp_web_set_ready',{
        p_room_id:state.room.id,p_session_token:session.token,p_ready:wantsReady
      });
      if(result?.round_locked){
        toast('Ready ครบ 7 Role · ระบบจบรอบให้แล้ว','success');
      }else if(result?.waiting_for_twist){
        toast('Ready ครบ 7 Role แต่ยังมี CRISIS UPDATE · ต้องเปิด Twist และยืนยัน Ready ใหม่','warning');
      }
      // Atomic Ready locking occurs inside the database transaction. Never
      // send a second client lock against a round that may have advanced.
      await refresh();
    }catch(e){toast(errText(e),'error');}
  });
}

function consequenceKey(round){return 'bcp_consequence_'+state.room.id+'_'+round;}
function consequenceHtml(){
  const r=(state?.round_results||[]).at(-1);
  if(!r||sessionStorage.getItem(consequenceKey(r.round_no)))return '';
  const next=state.room.status==='playing';
  return '<section class="round-consequence panel" aria-label="Round consequence"><div class="consequence-heading"><span class="eyebrow">ROUND '+r.round_no+' · RESULT</span><h2>'+esc(r.bc_after<=0?'MISSION FAILED':'ROUND COMPLETE')+'</h2></div><div class="consequence-metrics"><div><small>BC LOSS</small><strong>−'+Number(r.bc_loss)+'</strong></div><div><small>CASH USED</small><strong>฿'+money(r.cash_used_round)+'</strong></div><div><small>BC REMAINING</small><strong>'+Number(r.bc_after)+'</strong></div></div><p class="consequence-outcome">'+esc(r.outcome||'')+'</p><p class="consequence-hint">'+(next?'รอบถัดไปเริ่มนับเวลาแล้ว กด CONTINUE เพื่อกลับสู่เกม':'Simulation จบแล้ว ดูคำตอบและเหตุการณ์ย้อนหลังได้ใน Debrief')+'</p>'+(next?'<button id="consequenceDone" class="btn primary">CONTINUE · ROUND '+state.room.current_round+' →</button>':'')+'</section>';
}
function warnAtSeconds(sec){
  if(!state||!state.room||!state.room.id)return;
  for(const threshold of [60,30,10]){
    if(sec>threshold)continue;
    const key='bcp_warning_'+state.room.id+'_'+state.room.current_round+'_'+threshold;
    if(sessionStorage.getItem(key))continue;
    sessionStorage.setItem(key,'1');
    if(sec<threshold-2)continue;
    toast(threshold+' วินาทีสุดท้าย · ตรวจ Action และกด Ready',threshold<=10?'error':'');
    const el=$('#clock');if(el){el.classList.remove('clock-attention');void el.offsetWidth;el.classList.add('clock-attention');}
  }
}
function startClock(){
  clearInterval(clockTimer);
  const tick=async()=>{
    if(!state||state.room.status!=='playing')return;
    const el=$('#clock');
    if(state.room.paused_at){
      if(el){el.textContent='PAUSED';el.classList.add('warning');}
      return;
    }
    const now=Date.now()+serverOffsetMs,end=new Date(state.room.round_ends_at).getTime(),reveal=state.room.twist_reveal_at?new Date(state.room.twist_reveal_at).getTime():null;
    const sec=Math.max(0,Math.ceil((end-now)/1000));
    if(el){
      el.textContent=String(Math.floor(sec/60)).padStart(2,'0')+':'+String(sec%60).padStart(2,'0');
      el.classList.toggle('danger',sec<=30);
      el.classList.toggle('clock-warning',sec<=60&&sec>30);
      el.classList.toggle('clock-critical',sec<=10);
    }
    warnAtSeconds(sec);
    if(clockActionPending||busy)return;
    if(!(Number(state.room.scenario_set)===3&&Number(state.room.current_round)===3)&&!state.room.twist_revealed&&reveal&&now>=reveal&&sec>0){
      clockActionPending=true;
      try{
        const r=await rpc('bcp_web_reveal_twist',{p_room_id:state.room.id,p_session_token:session.token});
        if(r?.revealed)toast('CRISIS UPDATE — Twist เปิดแล้ว','error');
        await refresh();
      }catch(e){ if(!String(e?.message||'').includes('TWIST_ALREADY'))toast(errText(e),'error'); }
      finally{clockActionPending=false;}
    }else if(sec<=0){
      clockActionPending=true;
      try{
        await rpc('bcp_web_expire_round',{p_room_id:state.room.id,p_session_token:session.token});
        await refresh();
      }catch(e){
        if(!String(e?.message||'').includes('GAME_NOT_PLAYING'))toast(errText(e),'error');
      }finally{clockActionPending=false;}
    }
  };
  tick();clockTimer=setInterval(tick,500);
}

const PLAYTEST_METRICS=[
  {key:'rules_clarity',label:'ความชัดเจนของกติกา'},
  {key:'engagement',label:'ความสนุกและการมีส่วนร่วม'},
  {key:'bcp_realism',label:'ความสมจริงของสถานการณ์ BCP'},
  {key:'game_balance',label:'ความสมดุลของทรัพยากรและบทบาท'},
  {key:'collaboration',label:'การสื่อสารและการทำงานร่วมกัน'}
];

function reconstructReplay(events){
  const placements=new Map();
  for(const event of [...(events||[])].sort((a,b)=>new Date(a.created_at)-new Date(b.created_at))){
    const p=event.payload||{};
    if(event.event_type==='action_played'&&p.placement_id){
      const prior=placements.get(p.placement_id)||{};
      placements.set(p.placement_id,{
        ...prior,id:p.placement_id,site:p.site,chp_code:p.chp_code,
        card_key:p.card_key,cash_cost:p.cash_cost,
        actor_member_id:event.actor_member_id,
        created_at:event.created_at,round_no:event.round_no,
        position:prior.position||placements.size+1,
        removed:false
      });
    }
    if(event.event_type==='action_removed'&&p.placement_id&&placements.has(p.placement_id)){
      placements.get(p.placement_id).removed=true;
    }
    if(event.event_type==='deck_reordered'&&Array.isArray(p.placement_ids)){
      p.placement_ids.forEach((id,index)=>{if(placements.has(id))placements.get(id).position=index+1;});
    }
  }
  return [...placements.values()].filter(x=>!x.removed);
}
function replayEventLabel(e,catalog,members){
  const p=e.payload||{};
  const card=catalog.get(p.card_key);
  const title=card?.title||p.card_key||'';
  const action={
    action_played:'วางการ์ด',
    action_removed:'นำการ์ดออก',
    deck_reordered:'จัดลำดับการ์ด',
    round_locked:'จบรอบ',
    round_started:'เริ่มรอบ',
    twist_revealed:'เปิด Twist',
    member_joined:'ผู้เล่นเข้าห้อง',
    role_assigned:'กำหนด Role',
    ready_changed:'เปลี่ยนสถานะ Ready',
    game_started:'เริ่ม Simulation',
    game_paused:'Pause',
    game_resumed:'Resume'
  }[e.event_type]||String(e.event_type||'Event').replaceAll('_',' ');
  const who=members.get(e.actor_member_id);
  const when=e.created_at?new Date(e.created_at).toLocaleTimeString('th-TH',{hour:'2-digit',minute:'2-digit',second:'2-digit'}):'–';
  return '<div class="replay-event"><time>'+esc(when)+'</time><b>'+esc(action)+'</b><span>'+esc([p.site,p.chp_code,title].filter(Boolean).join(' · '))+'</span><small>'+esc(who?.display_name||'System')+'</small></div>';
}
function playtestFormHtml(canSubmit){
  if(!canSubmit)return '<p class="muted">สลับจาก Admin Console ไปยัง TEST ROLE เพื่อส่งผลประเมินในมุมผู้เล่นได้</p>';
  const metrics=PLAYTEST_METRICS.map((m,i)=>
    '<label class="playtest-metric"><span>'+esc(m.label)+'</span><select class="select" data-feedback="'+m.key+'" required><option value="">เลือกคะแนน</option>'+[1,2,3,4,5].map(n=>'<option value="'+n+'">'+n+' · '+(n===1?'น้อยที่สุด':n===5?'มากที่สุด':'')+'</option>').join('')+'</select></label>'
  ).join('');
  return '<div class="playtest-intro">ให้คะแนน 1 = น้อยที่สุด และ 5 = มากที่สุด เพื่อประเมินคุณภาพต้นแบบเกม ไม่ใช่คะแนนผู้เล่น</div><div class="playtest-metrics">'+metrics+'</div><label class="playtest-comment">จุดที่เข้าใจยากหรือไม่สมเหตุผล<textarea id="feedbackConfusing" maxlength="1500" rows="3" placeholder="เช่น กติกา Action, ลำดับ, บทบาท หรือ Scenario"></textarea></label><label class="playtest-comment">สิ่งที่อยากให้ปรับก่อนทำ Board Game จริง<textarea id="feedbackSuggestion" maxlength="1500" rows="3" placeholder="ข้อเสนอแนะเพิ่มเติม"></textarea></label><button id="savePlaytestFeedback" class="btn primary">SAVE EVALUATION</button><p id="feedbackSaveStatus" role="status" aria-live="polite" class="muted small-text"></p>';
}
function feedbackStatsHtml(stats){
  if(!stats)return '<p class="muted">ยังอ่านภาพรวมการประเมินไม่ได้</p>';
  const av=stats.averages||{};
  const summary=PLAYTEST_METRICS.map(m=>'<div class="feedback-stat"><span>'+esc(m.label)+'</span><strong>'+ (av[m.key]==null?'—':Number(av[m.key]).toFixed(2))+' / 5</strong></div>').join('');
  const notes=(stats.comments||[]).map(x=>
    '<div class="feedback-note">'+(x.confusing_point?'<p><b>จุดที่ติดขัด:</b> '+esc(x.confusing_point)+'</p>':'')+
    (x.suggested_improvement?'<p><b>เสนอให้ปรับ:</b> '+esc(x.suggested_improvement)+'</p>':'')+'</div>'
  ).join('');
  return '<div class="feedback-stats"><b>ผลประเมินจาก '+Number(stats.count||0)+' คน</b>'+summary+
    (notes?'<details><summary>อ่านข้อเสนอแนะ</summary>'+notes+'</details>':'')+'</div>';
}
async function savePlaytestFeedback(btn){
  const ratings={};
  for(const m of PLAYTEST_METRICS){
    const el=document.querySelector('[data-feedback="'+m.key+'"]');
    if(!el?.value)return toast('กรุณาให้คะแนนครบทั้ง 5 ด้าน','error');
    ratings[m.key]=Number(el.value);
  }
  return withButtonBusy(btn,'กำลังบันทึก…',async()=>{
    try{
      await rpc('bcp_web_submit_feedback',{
        p_room_id:state.room.id,p_session_token:session.token,
        p_rules_clarity:ratings.rules_clarity,p_engagement:ratings.engagement,
        p_bcp_realism:ratings.bcp_realism,p_game_balance:ratings.game_balance,
        p_collaboration:ratings.collaboration,
        p_confusing_point:$('#feedbackConfusing')?.value||'',
        p_suggested_improvement:$('#feedbackSuggestion')?.value||''
      });
      toast('SAVE EVALUATION แล้ว','success');
      const stats=await rpc('bcp_web_get_feedback_stats',{p_room_id:state.room.id,p_session_token:session.token});
      const zone=$('#feedbackResults');
      if(zone)zone.innerHTML=feedbackStatsHtml(stats);
      const text=$('#feedbackSaveStatus');if(text)text.textContent='บันทึกผลล่าสุดสำเร็จ สามารถแก้คะแนนแล้วบันทึกใหม่ได้';
    }catch(e){toast(errText(e),'error');}
  });
}

async function debrief(){
  document.getElementById('roleInviteOverlay')?.remove();
  stopRealtime();
  shell('<main class="page"><section class="panel" style="padding:26px"><span class="eyebrow">SIMULATION COMPLETE</span><h1>Debrief & Replay</h1><p>กำลังโหลด Debrief…</p></section></main>','<button id="leaveBtn" class="btn small ghost">EXIT</button>');
  $('#leaveBtn').onclick=e=>leave(e.currentTarget);
  try{
    const [d,feedback]=await Promise.all([
      rpc('bcp_web_get_debrief',{p_room_id:state.room.id,p_session_token:session.token}),
      rpc('bcp_web_get_feedback_stats',{p_room_id:state.room.id,p_session_token:session.token}).catch(()=>null)
    ]);
    const catalog=new Map((d.card_catalog||[]).map(c=>[c.card_key,c]));
    const members=new Map((d.members||[]).map(m=>[m.id,m]));
    const actualPlacements=reconstructReplay(d.replay||[]);
    const isDefeat=d.room.business_continuity<=0;
    const consequence=(state.round_results||[]).at(-1);
    const totals='<div class="debrief-summary"><div><small>FINAL BUSINESS CONTINUITY</small><b>'+Number(d.room.business_continuity)+'</b></div><div><small>CASH REMAINING</small><b>฿'+money(d.room.cash_remaining)+'</b></div></div>';
    const roundup=(d.rounds||[]).map(r=>
      '<div class="result-card"><small>ROUND '+r.round_no+'</small><b>BC '+r.summary.bc_after+'</b><span>−'+r.summary.bc_loss+' BC · Cash Used ฿'+money(r.summary.cash_used_round)+'</span><p>'+esc(r.summary.outcome||'')+'</p></div>'
    ).join('');
    const comparisons=(d.rounds||[]).map((r,idx)=>{
      const expected=(r.scoring?.expected_chps||[]);
      const reqKeys=new Set();
      const expectedCost=expected.reduce((sum,s)=>{
        const cards=(d.answer_key||[]).filter(a=>a.round_no===r.round_no&&a.site===s.site&&a.chp_code===s.chp_code&&a.source===s.source);
        cards.forEach(a=>reqKeys.add(a.card_key+'@'+a.site));
        return sum+cards.reduce((v,a)=>v+Number(a.cash_cost||0),0);
      },0);
      const actual=actualPlacements.filter(p=>p.round_no===r.round_no);
      const playedCost=Number(r.summary.cash_used_round||0);
      const chps=expected.map(s=>{
        const required=(d.answer_key||[]).filter(a=>a.round_no===r.round_no&&a.site===s.site&&a.chp_code===s.chp_code&&a.source===s.source);
        const expectedIds=new Set(required.map(a=>a.card_key));
        const missing=new Set(s.missing_cards||[]);
        const wasted=new Set(s.wasted_cards||[]);
        const placed=actual.filter(a=>a.site===s.site&&a.chp_code===s.chp_code).sort((a,b)=>a.position-b.position);
        const expectedRows=required.map(a=>'<div class="compare-line"><b>#'+a.seq+'</b><span>'+esc(a.title)+'</span><small>'+esc(a.role)+'</small></div>').join('')||'<p class="muted">CHP นี้ไม่มี Action ที่ต้องลงตามข้อมูลต้นฉบับ</p>';
        const actualRows=placed.map((p,i)=>{
          const info=catalog.get(p.card_key)||{};
          const label=missing.has(p.card_key)?'MISSING':wasted.has(p.card_key)?'WASTED':!expectedIds.has(p.card_key)?'EXTRA':'PLAYED';
          const actor=members.get(p.actor_member_id);
          return '<div class="compare-line"><b>#'+(i+1)+'</b><span>'+esc(info.title||p.card_key)+'<small>'+esc(actor?.display_name||'Unknown')+' · '+esc(p.created_at?new Date(p.created_at).toLocaleTimeString('th-TH'):'')+'</small></span><em class="audit-tag '+label.toLowerCase()+'">'+label+'</em></div>';
        }).join('')||'<p class="muted">ไม่ได้วางการ์ด</p>';
        const missingRows=[...missing].filter(k=>!placed.some(p=>p.card_key===k)).map(k=>'<div class="audit-missing">ขาด: '+esc(catalog.get(k)?.title||k)+'</div>').join('');
        return '<details class="chp-audit"><summary><b>'+esc(s.site)+' · '+esc(s.chp_code)+' · Level '+Number(s.actual_level)+'</b><span>BC −'+Number(s.chp_loss||0)+' · '+Number(s.response_cards||0)+'/'+Number(s.expected_cards||0)+' Actions</span></summary><div class="compare-grid"><div><h4>EXPECTED ACTIONS</h4>'+expectedRows+'</div><div><h4>TEAM RESPONSE</h4>'+actualRows+missingRows+'</div></div></details>';
      }).join('');
      const extras=actual.filter(a=>!expected.some(s=>s.site===a.site&&s.chp_code===a.chp_code));
      const extraHtml=extras.length?'<details class="chp-audit"><summary><b>EXTRA CHP</b><span>'+extras.length+' Actions</span></summary>'+extras.map(p=>'<div class="audit-missing">'+esc(p.site+' · '+p.chp_code+' · '+(catalog.get(p.card_key)?.title||p.card_key))+'</div>').join('')+'</details>':'';
      return '<details class="debrief-round" '+(idx===0?'open':'')+'><summary><span>ROUND '+r.round_no+'</span><b>BC −'+r.summary.bc_loss+' · CASH ฿'+money(playedCost)+'</b></summary><div class="round-analysis"><p class="muted">Required Cost ฿'+money(expectedCost)+' · Cash Spent ฿'+money(playedCost)+' · Difference ฿'+money(playedCost-expectedCost)+' (ใช้เงินน้อยกว่าไม่ได้แปลว่าตอบครบ หากยังขาดการ์ดที่จำเป็น)</p>'+chps+extraHtml+'</div></details>';
    }).join('');
    const events=(d.replay||[]).slice().sort((a,b)=>new Date(a.created_at)-new Date(b.created_at));
    const history='<details class="panel full-replay"><summary>EVENT REPLAY · '+events.length+' EVENTS</summary><div class="replay-list">'+events.map(e=>replayEventLabel(e,catalog,members)).join('')+'</div></details>';
    const headline=isDefeat?'MISSION FAILED · BC = 0':'SIMULATION COMPLETE';
    const feedbackView='<section class="panel playtest-panel"><div class="panel-head"><div><span class="eyebrow">PLAYTEST FEEDBACK</span><h2>Playtest Evaluation</h2><p>5 มิติของการทดสอบ ก่อนออกแบบกิจกรรมจริง</p></div></div><div id="feedbackResults">'+feedbackStatsHtml(feedback)+'</div><div class="feedback-form">'+playtestFormHtml(!!state.me.role_key)+'</div></section>';
    shell('<main class="page debrief-page">'+(consequence&&!sessionStorage.getItem(consequenceKey(consequence.round_no))?consequenceHtml():'')+'<section class="panel debrief-intro"><span class="eyebrow">'+esc(headline)+'</span><h1>Decision Debrief</h1><p>เปรียบเทียบการ์ดที่ควรใช้กับการตัดสินใจจริง เพื่อค้นหาจุดปรับปรุงเกม</p>'+totals+'<div class="result-grid">'+roundup+'</div></section><section class="panel bp-panel"><div class="panel-head"><div><h2>Basic Plan Decision Debrief</h2><p>ทบทวนการประเมิน เหตุผล การประสานงานและข้อเสนอของแต่ละ Role · ไม่ใช่คะแนนอัตโนมัติ</p></div></div>'+basicPlanRecordCards(d.basic_plan_records||[])+'</section><section class="panel debrief-analysis"><div class="panel-head"><div><h2>Expected vs Actual</h2><p>เฉลย CHP, Level และการ์ดที่ขาดหรือใช้ผิด เปิดให้ดูหลังจบ Simulation เท่านั้น</p></div></div>'+comparisons+'</section>'+history+feedbackView+'</main>','<button id="leaveBtn" class="btn small ghost">EXIT</button>');
    $('#leaveBtn').onclick=e=>leave(e.currentTarget);
    if($('#savePlaytestFeedback'))$('#savePlaytestFeedback').onclick=e=>savePlaytestFeedback(e.currentTarget);
  }catch(e){
    toast('Debrief โหลดไม่สำเร็จ: '+errText(e),'error');
    const p=document.querySelector('.page .panel p');if(p)p.textContent='โหลด Debrief ไม่สำเร็จ กรุณา Refresh หรือกลับเข้า Session ใหม่';
  }
}

async function heartbeat(){
  if(!session||!state)return;
  const token=adminToken();
  try{
    const h=await rpc('bcp_web_heartbeat',{p_room_id:session.roomId,p_session_token:token});
    if(h?.server_now) serverOffsetMs=new Date(h.server_now).getTime()-Date.now();
    setConnectionState('online');
    if(h.room_status==='closed') await refresh();
  }catch(e){
    setConnectionState(navigator.onLine?'degraded':'offline');
    if((e?.message||'').includes('MEMBER_REQUIRED')&&!session.adminToken){
      toast('Session นี้หมดอายุหรือออกจากห้องแล้ว','error');
    }
  }
}
function scheduleRealtimeRefresh(){
  if(realtimeDebounceTimer)return;
  realtimeDebounceTimer=setTimeout(()=>{realtimeDebounceTimer=null;refresh();},200);
}
function startRealtime(){
  stopRealtime(false);
  channel=sb.channel('bcp-room-'+session.roomId)
    .on('postgres_changes',{event:'*',schema:'public',table:'bcp_web_live_signals',filter:'room_id=eq.'+session.roomId},scheduleRealtimeRefresh)
    .subscribe(status=>{
      if(status==='SUBSCRIBED') setConnectionState('online');
      else if(status==='CHANNEL_ERROR'||status==='TIMED_OUT'||status==='CLOSED') setConnectionState(navigator.onLine?'degraded':'offline');
    });
  refreshTimer=setInterval(()=>refresh(),30000);
  heartbeatTimer=setInterval(heartbeat,15000);
  heartbeat();
}
function stopRealtime(clearClock=true){
  if(realtimeDebounceTimer){clearTimeout(realtimeDebounceTimer);realtimeDebounceTimer=null;}
  if(channel){sb.removeChannel(channel);channel=null;}
  if(refreshTimer){clearInterval(refreshTimer);refreshTimer=null;}
  if(heartbeatTimer){clearInterval(heartbeatTimer);heartbeatTimer=null;}
  if(clearClock&&clockTimer){clearInterval(clockTimer);clockTimer=null;}
}

async function launchCentralDisplay(button){
  if(!state?.room||!hasAdminControl())return toast('เฉพาะ Admin ที่เปิด Central Display ได้','error');
  // Open a blank tab synchronously to avoid popup blockers following asynchronous RPC.
  const tab=window.open('about:blank','_blank');
  if(tab){tab.document.title='Opening BCP Central Display';tab.document.body.innerHTML='<p style="font:20px sans-serif;padding:36px">Connecting to BCP Central Display…</p>';}
  return withButtonBusy(button,'OPENING DISPLAY…',async()=>{
    try{
      const roomId=state.room.id;
      const reply=await rpc('bcp_web_issue_display_token',{p_room_id:roomId,p_session_token:adminToken()});
      const fragment=new URLSearchParams({room:reply.room_id,token:reply.display_token});
      const url=new URL('./display.html',location.href);
      url.hash=fragment.toString(); // Fragment is not transmitted in HTTP requests.
      if(tab&&!tab.closed){tab.location.assign(url.href);}
      else window.prompt('เบราว์เซอร์บล็อกหน้าต่างใหม่ ให้คัดลอกลิงก์นี้ไปเปิดในจอกลาง',url.href);
      toast('เปิด Central Display แล้ว · การเปิดใหม่จะยกเลิกสิทธิ์จอเดิม','success');
    }catch(e){
      if(tab&&!tab.closed)tab.close();
      toast('เปิดจอกลางไม่สำเร็จ: '+errText(e),'error');
    }
  });
}
async function revokeCentralDisplay(button){
  if(!hasAdminControl()||!state?.room)return;
  if(!confirm('ยกเลิกสิทธิ์ Central Display ที่เปิดอยู่? หน้าจอเดิมจะหยุดรับข้อมูล'))return;
  return withButtonBusy(button,'REVOKING…',async()=>{
    try{
      await rpc('bcp_web_revoke_display_token',{p_room_id:state.room.id,p_session_token:adminToken()});
      toast('ยกเลิกสิทธิ์ Central Display แล้ว','success');
    }catch(e){toast(errText(e),'error');}
  });
}
document.addEventListener('click',e=>{
  const launch=e.target.closest('[data-open-central-display]');
  if(launch){e.preventDefault();launchCentralDisplay(launch);return;}
  const revoke=e.target.closest('[data-stop-central-display]');
  if(revoke){e.preventDefault();revokeCentralDisplay(revoke);}
});

document.addEventListener('pointerdown',e=>{
  const btn=e.target.closest('button');
  if(btn)pulseButton(btn);
});

window.addEventListener('online',()=>{setConnectionState('connecting');if(session){heartbeat();refresh();}});
window.addEventListener('offline',()=>setConnectionState('offline'));

landing();
if(session) refresh(true);


