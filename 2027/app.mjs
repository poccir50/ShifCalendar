import {defaults, shifts, effects, newState, validDay, validate, roster, upcoming, dayKey,
  addDays, atSeoul, weekday, dateText, monthText, moveMonth, workHours, readBackup, eventCalendar} from './model.mjs';

const $ = id => document.getElementById(id);
const esc = value => String(value ?? '').replace(/[&<>"']/g, c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const icon = name => `<i class="ico i-${name}" aria-hidden="true"></i>`;
const options = (pairs,current) => pairs.map(([value,label])=>`<option value="${esc(value)}" ${String(value)===String(current)?'selected':''}>${esc(label)}</option>`).join('');
const field = (label,control) => `<label class="field">${label}${control}</label>`;
const input = (type,name,value,extra='') => `<input type="${type}" name="${name}" value="${esc(value)}" ${extra}>`;
const action = (id, label, style='soft', attrs='') => `<button type="button" class="btn ${style}" data-action="${id}" ${attrs}>${label}</button>`;
const storeKey = 'shiftmate.web.2027.v1';
const feed = 'https://cdn.jsdelivr.net/gh/poccir50/ShifCalendar@feature%2Fshiftmate-2027-native/iphone/a.ics';
const guide = 'https://github.com/poccir50/ShifCalendar/blob/a10c9acd576237d89f8066b8a1d7d89129c78d74/iphone/README.md';
const tabNames = ['calendar','alarms','events','settings'];
const labels = {주간:'주간근무',야간:'야간근무',휴무:'휴무'};
const shiftIcons = {주간:'sun',야간:'moon-stars',휴무:'cup-hot'};
const shiftClass = i => i.company ? 's-company' : ({주간:'s-day',야간:'s-night',휴무:'s-off'}[i.shift]);
const todayKey = () => dayKey(new Date());
const initialDate = new URLSearchParams(location.search).get('date');
let selected = validDay(initialDate) ? initialDate : (todayKey() < '2027-01-01' ? '2027-01-01' : todayKey());
let month = selected.slice(0,7), tab = 'calendar', eventFilter = 'upcoming';
let seed, state, model, blockedStorage = false, toastTimer, lastMinute = '';
let pickedYear = month.slice(0,4), lastDay = todayKey();
let dueSince = Date.now();
const reminded = new Set();

function message(text) {
  clearTimeout(toastTimer);
  const target = $('sheet').open ? $('sheet-message') : null;
  if (target) { target.hidden = false; target.textContent = text; return; }
  $('toast').textContent = text; $('toast').hidden = false;
  toastTimer = setTimeout(()=>{ $('toast').hidden = true; }, 4200);
}
function persist(change, replacing = false) {
  if (blockedStorage && !replacing) throw new Error('저장된 데이터를 읽지 못했습니다. 설정에서 백업을 복원해 주세요.');
  const latest = !replacing && localStorage.getItem(storeKey);
  const next = replacing ? change : (latest ? validate(JSON.parse(latest)) : structuredClone(state));
  if (!replacing) change(next);
  validate(next);
  localStorage.setItem(storeKey,JSON.stringify(next));
  blockedStorage = false;
  state = next;
  model = roster(seed,state);
  render();
}
function loadState() {
  let readingLegacy = false;
  try {
    const raw = localStorage.getItem(storeKey);
    if (raw !== null) return validate(JSON.parse(raw));
    const old = ['sm.s','sm.h','sm.e'].map(k=>localStorage.getItem(k));
    if (old.some(v=>v !== null)) {
      readingLegacy = true;
      const migrated = readBackup({S:JSON.parse(old[0] || '{}'),H:JSON.parse(old[1] || '{}'),E:JSON.parse(old[2] || '{}')},seed);
      localStorage.setItem(storeKey,JSON.stringify(migrated));
      message('기존 ShiftMate의 일정과 설정을 가져왔습니다.');
      return migrated;
    }
  } catch {
    blockedStorage = !readingLegacy;
    message(readingLegacy ? '이전 웹 데이터는 원래 달력에 보관되어 있습니다. 설정에서 백업 파일로 옮길 수 있습니다.' : '저장 정보를 열 수 없습니다. 설정에서 백업 파일을 복원해 주세요.');
  }
  return newState();
}
function closeSheet() { if ($('sheet').open) $('sheet').close(); }
function showSheet(title, content, onSubmit) {
  const dialog = $('sheet');
  $('sheet-title').textContent = title;
  $('sheet-body').innerHTML = content + '<p class="inline-note" id="sheet-message" role="status" hidden></p>';
  dialog.onsubmit = e => {
    e.preventDefault();
    if (!onSubmit) return;
    try { onSubmit(new FormData(e.target), e.target); } catch (err) { message(err.message || '저장하지 못했습니다.'); }
  };
  if (!dialog.open) dialog.showModal();
  dialog.scrollTop = 0;
  $('close-sheet').focus({preventScroll:true});
}
function pickTab(name, write = true) {
  if (!state) return;
  tab = tabNames.includes(name) ? name : 'calendar';
  if (write && location.hash !== '#'+tab) history.pushState(null,'','#'+tab);
  closeSheet();
  for (const v of tabNames) $('view-'+v).hidden = v !== tab;
  document.querySelectorAll('.tabs [data-tab]').forEach(b => {
    if (b.dataset.tab === tab) b.setAttribute('aria-current','page'); else b.removeAttribute('aria-current');
  });
  render();
  window.scrollTo(0,0);
}
function render() {
  if (!model) return;
  $('team').textContent = state.prefs.displayName || state.prefs.team;
  if (tab === 'calendar') renderCalendar();
  else if (tab === 'alarms') renderAlarms();
  else if (tab === 'events') renderEvents();
  else renderSettings();
}
function summaryCards(now) {
  const k = dayKey(now), info = model.info(k), p = state.prefs;
  const {work,wakes} = upcoming(model,p,now,1);
  $('hero').className = 'hero '+(info.shift === '야간'?'night-hero':info.shift === '휴무'?'off-hero':'');
  $('hero').innerHTML = `<div><div class="hero-label">오늘 · ${dateText(k)}</div>
    <h1>${icon(shiftIcons[info.shift])}${info.company?'회사 휴무':labels[info.shift]}</h1>
    <div class="hero-hours">${workHours(info.shift,p)}${info.verified?'':' · 예상'}</div></div>
    <div class="hero-next"><div class="hero-label">${icon('alarm')}다음 주간 기상</div>
    <div class="hero-time">${wakes.length?p.wake:'—'}</div><div class="hero-note">${wakes.length?dateText(wakes[0]):'확정 일정 없음'}</div></div>`;
  $('next-work').innerHTML = work ? `<strong>${dateText(work.key)} · ${work.start}</strong><div class="minor">${labels[work.shift]}${work.verified?'':' · 예상'}</div>` : '<p class="empty">예정된 출근이 없습니다.</p>';
}
function calendarGrid() {
  const start = month+'-01', next = moveMonth(month,1)+'-01', today = todayKey();
  const cells = Array.from({length:weekday(start)},()=>'<span class="ghost" aria-hidden="true"></span>');
  const eventDays = new Set(state.events.map(e=>e.day));
  let unknown = false;
  for (let k=start;k<next;k=addDays(k,1)) {
    const info = model.info(k), dow = weekday(k);
    if (!info.verified) unknown = true;
    const title = info.company?'회사휴무':info.shift;
    const cellLabel = info.company ? '<span class="full-label">회사휴무</span><span class="short-label">휴일</span>' : title;
    const cls = ['day-cell', k===today?'today':'', k===selected?'selected':'', dow===0?'sunday':dow===6?'saturday':'', !info.verified?'estimate':''].join(' ');
    const label = dateText(k)+' '+title+(k===today?' · 오늘':'')+(!info.verified?' · 예상':'')+(eventDays.has(k)?' · 개인 일정':'');
    cells.push(`<button class="${cls}" data-date="${k}" aria-label="${label}" aria-pressed="${k===selected}" ${k===today?'aria-current="date"':''}>
      <span class="number">${Number(k.slice(8))}</span><span class="shift ${shiftClass(info)}">${cellLabel}</span>
      ${eventDays.has(k)?'<b class="event-mark" aria-hidden="true"></b>':''}</button>`);
  }
  $('month-title').textContent = monthText(month);
  $('grid').innerHTML = cells.join('');
  $('unconfirmed').hidden = !unknown;
}
const orderedEvents = list => [...list].sort((a,b)=>a.day.localeCompare(b.day) || (a.time||'').localeCompare(b.time||'') || a.title.localeCompare(b.title,'ko'));
function eventRow(e, fullDate = false) {
  const caption = [fullDate?dateText(e.day):'', e.time || '하루 종일', e.lead !== null ? (e.lead?'알림 '+e.lead+'분 전':'정시 알림'):''].filter(Boolean).join(' · ');
  return `<button class="list-row" data-action="event" data-id="${esc(e.id)}"><span><strong class="event-name"><b class="dot d-event"></b> ${esc(e.title)}</strong><small>${esc(caption)}</small></span>${icon('chevron-right')}</button>`;
}
function detail(k, withDate) {
  const i = model.info(k), events = orderedEvents(state.events.filter(e=>e.day===k));
  const notes = i.notes.map(n=>`<div class="annotation">${esc(n.name)}</div>`).join('');
  return `${withDate?`<div class="detail-date"><div class="subheading">선택한 날짜</div><h2>${dateText(k)}</h2></div>`:''}
    <div class="spread"><span class="chip ${shiftClass(i)}">${icon(shiftIcons[i.shift])}${i.company?'회사 휴무':labels[i.shift]}</span>
    <span class="minor">${i.changed?'직접 변경':!i.verified?'예상 근무':''}</span></div>
    <div class="hours">${workHours(i.shift,state.prefs)}</div>
    ${i.shift==='주간'?`<div class="minor">주간 기상 ${state.prefs.wake}${i.verified?'':' · 회사 달력 미확인'}</div>`:''}${notes}
    <div class="detail-actions">${action('change-shift',icon('pencil')+'근무 변경')}</div>
    <div class="divider"></div><div class="spread"><strong>개인 일정</strong>${action('new-event',icon('plus-lg')+'추가')}</div>
    ${events.length?events.map(e=>eventRow(e)).join(''):'<div class="empty">등록된 일정이 없습니다.</div>'}`;
}
function renderCalendar() {
  summaryCards(new Date()); calendarGrid(); $('selected').innerHTML = detail(selected,true);
}
function chooseDay(k, openMobile = false) {
  selected=k; month=k.slice(0,7); renderCalendar();
  if (openMobile && matchMedia('(max-width:740px)').matches) showSheet(dateText(k),detail(k,false));
}
function showMonth() {
  const y = Number(month.slice(0,4)), m = Number(month.slice(5,7));
  showSheet('연도와 월 선택',`<form><div class="pair">${field('연도',input('number','year',y,'min="1000" max="9998" required'))}${field('월','<select name="month">'+options(Array.from({length:12},(_,i)=>[i+1,(i+1)+'월']),m)+'</select>')}</div><div class="form-actions"><button class="btn primary">이동</button></div></form>`, f=>{
    const date = f.get('year')+'-'+f.get('month').padStart(2,'0')+'-01';
    if (!validDay(date)) throw new Error('연도와 월을 확인해 주세요.');
    closeSheet(); chooseDay(date);
  });
}
function editShift() {
  const current = state.overrides[selected] || '', k = selected;
  showSheet('날짜별 근무 변경',`<form><p class="sheet-help">${dateText(k)}</p>${field('근무 유형','<select name="shift">'+options([['','기본 근무표 따르기'],...shifts.map(s=>[s,s])],current)+'</select>')}<div class="form-actions"><button class="btn primary">저장</button></div></form>`, f=>{
    persist(s=>{const v=f.get('shift'); if (v) s.overrides[k]=v; else delete s.overrides[k];});
    closeSheet(); message('근무 변경을 저장했습니다.');
  });
}
function renderAlarms() {
  const p=state.prefs, {wakes}=upcoming(model,p,new Date(),8);
  $('wake-hero').innerHTML=`<div><div class="hero-label">${icon('alarm')}다음 주간 기상</div><div class="hero-time">${wakes.length?p.wake:'—'}</div><div class="hero-note">${wakes.length?dateText(wakes[0])+' · '+esc(p.displayName||p.team):'확정된 주간근무가 없습니다.'}</div></div>`;
  $('wake-list').innerHTML=wakes.length?wakes.map(k=>`<button class="list-row" data-action="show-date" data-key="${k}"><span>${dateText(k)}</span><time>${p.wake}</time></button>`).join(''):'<p class="empty">확인된 주간근무일이 없습니다.</p>';
}
function renderEvents() {
  document.querySelectorAll('[data-filter]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.filter===eventFilter)));
  const now=Date.now(),today=todayKey();
  const list=orderedEvents(state.events.filter(e=>eventFilter==='all' || (e.time?atSeoul(e.day,e.time)>=now:e.day>=today)));
  $('all-events').innerHTML=list.length?list.map(e=>eventRow(e,true)).join(''):`<div class="empty-block">${icon('journal-text')}${eventFilter==='all'?'등록된 개인 일정이 없습니다.':'다가오는 개인 일정이 없습니다.'}</div>`;
}
function exportFile(name, data, type) {
  const url = URL.createObjectURL(new Blob([data],{type}));
  const a = document.createElement('a'); a.href=url; a.download=name; document.body.append(a); a.click(); a.remove();
  setTimeout(()=>URL.revokeObjectURL(url),30000);
}
function openEvent(id, day = selected) {
  const existing=state.events.find(e=>e.id===id);
  const e=existing || {day,title:'',time:'',memo:'',lead:null};
  const leads=[['','없음'],['0','정시'],['10','10분 전'],['30','30분 전'],['60','1시간 전'],['1440','하루 전']];
  if (e.lead!==null && !leads.some(([v])=>v===String(e.lead))) leads.push([String(e.lead),e.lead+'분 전']);
  const form=`<form>${field('일정 이름',input('text','title',e.title,'required maxlength="180" autocomplete="off"'))}
    <div class="pair">${field('날짜',input('date','day',e.day,'required'))}${field('시간 (선택)',input('time','time',e.time))}</div>
    ${field('사전 알림','<select name="lead">'+options(leads,e.lead??'')+'</select>')}
    ${field('메모','<textarea name="memo" maxlength="8000">'+esc(e.memo)+'</textarea>')}
    <p class="sheet-help">페이지를 보는 동안 일정 알림을 표시합니다. 아이폰 캘린더로 내보내면 사전 알림도 함께 담깁니다.</p>
    <div class="form-actions">${existing?action('delete-event','삭제','danger','data-id="'+esc(id)+'"')+action('export-event','캘린더로 내보내기','soft','data-id="'+esc(id)+'"'):''}<button class="btn primary">일정 저장</button></div></form>`;
  showSheet(existing?'개인 일정 수정':'개인 일정 추가',form,f=>{
    const item={id:existing?.id || crypto.randomUUID(),title:f.get('title').trim(),day:f.get('day'),time:f.get('time'),memo:f.get('memo').trim(),lead:f.get('lead')===''?null:Number(f.get('lead'))};
    if (item.lead!==null && !item.time) throw new Error('사전 알림을 쓰려면 일정 시간을 입력해 주세요.');
    persist(s=>{const idx=s.events.findIndex(v=>v.id===item.id); if (existing && idx<0) throw new Error('다른 창에서 이 일정이 삭제되었습니다.'); if(idx<0) s.events.push(item); else s.events[idx]=item;});
    if (tab==='calendar') chooseDay(item.day);
    closeSheet(); message('일정을 저장했습니다.');
  });
}
function renderSettings() {
  const p=state.prefs;
  const rows=[['근무조',p.displayName||p.team],['주간',workHours('주간',p)],['야간',workHours('야간',p)],['주간 기상',p.wake],['A조 기준일',p.base+' · '+p.baseShift]];
  $('preference-summary').innerHTML='<dl>'+rows.map(([k,v])=>'<dt>'+k+'</dt><dd>'+esc(v)+'</dd>').join('')+'</dl>';
  const reviewed = model.verifiedThrough('2027');
  $('company-summary').textContent = reviewed?'2027년 회사 달력 확인 범위 · '+reviewed+'까지':'연도별 휴무와 정상조업 날짜를 관리합니다.';
}
function editPrefs() {
  const p=state.prefs, times=[['주간 시작','ds'],['주간 종료','de'],['야간 시작','ns'],['야간 종료','ne']];
  showSheet('근무조·시간 변경',`<form>${field('근무조','<select name="team">'+options([['A조',p.displayName ? p.displayName+' (A조 주기)' : 'A조'],['B조','B조']],p.team)+'</select>')}
    <div class="pair">${times.map(([l,k])=>field(l,input('time',k,p[k],'required'))).join('')}</div>
    ${field('주간 기상',input('time','wake',p.wake,'required'))}
    <div class="pair">${field('교대 기준일',input('date','base',p.base,'required'))}${field('기준 주의 A조','<select name="baseShift">'+options([['주간','주간'],['야간','야간']],p.baseShift)+'</select>')}</div>
    <label class="check"><input type="checkbox" name="office" ${p.office?'checked':''}>일반직·영업직 휴무도 적용</label><div class="form-actions"><button class="btn primary">설정 저장</button></div></form>`, f=>{
    const prefs=Object.fromEntries(f); prefs.office=f.has('office');
    if (p.displayName && prefs.team===p.team) prefs.displayName=p.displayName;
    persist(s=>{s.prefs=prefs;}); closeSheet(); message('근무 설정을 저장했습니다.');
  });
}
function showRules(year=pickedYear) {
  pickedYear=year;
  const list=Array.from(model.rules.values()).filter(r=>r.start.startsWith(year+'-')).sort((a,b)=>a.start.localeCompare(b.start));
  const rows=list.map(r=>`<button class="list-row" data-action="edit-rule" data-id="${esc(r.id)}"><span><strong>${esc(r.name)}</strong><small>${r.start}${r.start!==r.end?' ~ '+r.end:''} · ${effects[r.effect]}</small></span>${icon('pencil')}</button>`).join('');
  showSheet('연도별 회사 달력',`<form data-purpose="year"><div class="pair">${field('관리할 연도',input('number','year',year,'min="1000" max="9998" required'))}<div class="form-actions"><button class="btn soft">연도 열기</button></div></div></form>
    <div class="divider"></div><form data-purpose="verify">${field('회사 자료 확인 완료일',input('date','through',model.verifiedThrough(year),'required min="'+year+'-01-01" max="'+year+'-12-31"'))}
    <p class="sheet-help">이 날짜까지의 기본 교대표를 기상일 계산에 포함합니다.</p><div class="form-actions"><button class="btn soft">확인 범위 저장</button></div></form>
    <div class="divider"></div><div class="spread"><strong>회사 일정 ${list.length}건</strong>${action('new-rule',icon('plus-lg')+'추가')}</div>${rows || '<p class="empty">등록된 회사 일정이 없습니다.</p>'}`, (f,form)=>{
    if(form.dataset.purpose==='year') {showRules(f.get('year'));return;}
    const d=f.get('through');
    if(!d.startsWith(year+'-')) throw new Error('선택한 연도 안의 날짜를 입력해 주세요.');
    persist(s=>{s.through[year]=d;}); showRules(year); message('확인 범위를 저장했습니다.');
  });
}
function editRule(id) {
  const existing=model.rules.get(id);
  const r=existing || {name:'',start:pickedYear+'-01-01',end:pickedYear+'-01-01',effect:'closed'};
  showSheet(existing?'회사 일정 수정':'회사 일정 추가',`<form>${field('이름',input('text','name',r.name,'required maxlength="180"'))}
    <div class="pair">${field('시작일',input('date','start',r.start,'required'))}${field('종료일',input('date','end',r.end,'required'))}</div>
    ${field('적용 대상','<select name="effect">'+options(Object.entries(effects),r.effect)+'</select>')}
    <div class="form-actions">${existing?action('delete-rule','삭제','danger','data-id="'+esc(id)+'"'):''}<button class="btn primary">저장</button></div></form>`,f=>{
    const rule={...Object.fromEntries(f),id:id||crypto.randomUUID()}; rule.name=rule.name.trim();
    if(!rule.start.startsWith(pickedYear+'-') || !rule.end.startsWith(pickedYear+'-') || rule.end<rule.start) throw new Error('관리 연도 안에서 시작일과 종료일을 확인해 주세요.');
    persist(s=>{s.ruleChanges[rule.id]=rule;}); showRules(pickedYear); message('회사 일정을 저장했습니다.');
  });
}
async function copyFeed() {
  try {await navigator.clipboard.writeText(feed);message('구독 주소를 복사했습니다.');}
  catch {showSheet('구독 주소 복사',field('주소를 길게 눌러 복사하세요',input('url','feed',feed,'readonly')));}
}
async function exportEvent(id) {
  const e=state.events.find(v=>v.id===id);
  if (!e) return;
  const contents=eventCalendar(e), name='ShiftMate-'+e.day+'.ics';
  const file=new File([contents],name,{type:'text/calendar'});
  if (navigator.canShare?.({files:[file]})) {
    try {await navigator.share({files:[file],title:e.title});return;} catch(err) {if(err.name==='AbortError') return;}
  }
  exportFile(name,contents,'text/calendar;charset=utf-8');
}
function respond(actionId, data) {
  switch(actionId) {
    case 'change-shift': return editShift();
    case 'new-event': return openEvent(null,selected);
    case 'event': return openEvent(data.id);
    case 'export-event': return exportEvent(data.id);
    case 'delete-event':
      if (confirm('이 개인 일정을 삭제할까요?')) {persist(s=>{s.events=s.events.filter(e=>e.id!==data.id);});closeSheet();message('일정을 삭제했습니다.');}
      return;
    case 'show-date': pickTab('calendar'); chooseDay(data.key,true); return;
    case 'new-rule': return editRule();
    case 'edit-rule': return editRule(data.id);
    case 'delete-rule':
      if (confirm('이 회사 일정을 근무표에서 삭제할까요?')) {persist(s=>{s.ruleChanges[data.id]=null;});showRules();message('회사 일정을 삭제했습니다.');}
  }
}
function bind() {
  $('subscribe').href=feed.replace('https:','webcal:'); $('clock-guide').href=guide;
  $('copy-feed').onclick=copyFeed; $('close-sheet').onclick=closeSheet;
  $('sheet').addEventListener('click', e=>{if(e.target===$('sheet')){const b=$('sheet').getBoundingClientRect();if(e.clientX<b.left||e.clientX>b.right||e.clientY<b.top||e.clientY>b.bottom)closeSheet();}});
  document.body.addEventListener('click',async e=>{
    const b=e.target.closest('button'); if(!b || !state) return;
    try {
      if(b.dataset.tab) pickTab(b.dataset.tab);
      else if(b.dataset.date) chooseDay(b.dataset.date,true);
      else if(b.dataset.step) chooseDay(moveMonth(month,Number(b.dataset.step))+'-01');
      else if(b.dataset.filter) {eventFilter=b.dataset.filter;renderEvents();}
      else if(b.dataset.action) await respond(b.dataset.action,b.dataset);
    } catch(error) {message(error.message || '변경을 저장하지 못했습니다.');}
  });
  $('today-btn').onclick=()=>chooseDay(todayKey()); $('pick-month').onclick=showMonth;
  $('add-event').onclick=()=>openEvent(null,todayKey()); $('edit-prefs').onclick=editPrefs; $('rules-btn').onclick=()=>showRules(month.slice(0,4));
  $('export').onclick=()=>exportFile('ShiftMate-'+todayKey()+'.json',JSON.stringify({format:'ShiftMate-Web-2027-v1',data:state},null,2),'application/json');
  $('import').onclick=()=>$('backup-file').click();
  $('backup-file').onchange=async e=>{
    const file=e.target.files?.[0]; if(!file)return;
    try {
      const next=readBackup(JSON.parse(await file.text()),seed);
      if(confirm('현재 웹 데이터를 이 백업으로 교체할까요? 개인 일정 '+next.events.length+'건이 들어 있습니다.')) {
        persist(next,true); message('백업을 복원했습니다.');
      }
    } catch(err) {message(err.message || '백업 파일을 열 수 없습니다.');} finally {e.target.value='';}
  };
  window.addEventListener('popstate',()=>pickTab(location.hash.slice(1),false));
  window.addEventListener('storage',e=>{if(e.key===storeKey && e.newValue){try {state=validate(JSON.parse(e.newValue));model=roster(seed,state);render();}catch{message('다른 창의 저장 정보를 읽지 못했습니다.');}}});
}
function tick() {
  if (document.hidden || !state) return;
  const now = new Date(), minute = Math.floor(now.getTime()/60000);
  if (minute !== lastMinute && !$('sheet').open) {
    const key=dayKey(now);
    if (key!==lastDay) render();
    else if (tab==='calendar') summaryCards(now);
    else if (tab==='alarms') renderAlarms();
    else if (tab==='events' && eventFilter==='upcoming') renderEvents();
    lastMinute=minute; lastDay=key;
  }
  for (const e of state.events) {
    if (!e.time || e.lead===null) continue;
    const fire=atSeoul(e.day,e.time)-e.lead*60000, token=e.id+'|'+fire;
    if (!reminded.has(token) && fire>dueSince && fire<=now.getTime()) {
      reminded.add(token); message('일정 알림 · '+e.title+' · '+e.time);
    }
  }
  dueSince=now.getTime();
}
async function start() {
  if ('serviceWorker' in navigator) navigator.serviceWorker.register('./sw.js',{scope:'./',updateViaCache:'none'}).catch(()=>{});
  try {
    const response=await fetch('./calendar.json');
    if(!response.ok) throw new Error('calendar');
    seed=await response.json();
    state=loadState();model=roster(seed,state);bind();
    $('loading').hidden=true;pickTab(location.hash.slice(1),false);
    document.addEventListener('visibilitychange',()=>{if(!document.hidden){dueSince=Date.now()-1000;tick();}});
    window.addEventListener('pageshow',tick);
    setInterval(tick,15000);
  } catch {
    $('loading').innerHTML='근무표를 열지 못했습니다. 인터넷 연결을 확인한 뒤 <button class="btn soft" id="retry">다시 열기</button>를 누르세요.';
    $('retry').onclick=()=>location.reload();
  }
}
start();
