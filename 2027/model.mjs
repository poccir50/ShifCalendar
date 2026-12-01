export const defaults = {
  team: 'A조', base: '2026-08-10', baseShift: '주간', ds: '06:45', de: '15:30',
  ns: '15:35', ne: '00:20', wake: '04:50', office: false
};
export const shifts = ['주간', '야간', '휴무'];
export const effects = {
  closed: '모두 휴무', secondOff: '2직만 휴무', secondShort: '2직 후반 4시간 유급휴무',
  working: '정상조업', officeOff: '일반직·영업직만 휴무', note: '안내'
};
const DAY = 86400000;
const seoulDate = new Intl.DateTimeFormat('sv-SE', {timeZone: 'Asia/Seoul', year: 'numeric', month: '2-digit', day: '2-digit'});
const weekdays = ['일', '월', '화', '수', '목', '금', '토'];
const isObject = v => v !== null && typeof v === 'object' && !Array.isArray(v);
export const newState = () => ({version: 1, prefs: {...defaults}, overrides: {}, ruleChanges: {}, through: {}, events: []});
const midnight = key => Date.parse(key + 'T00:00:00Z');
export const dayKey = date => seoulDate.format(date);
export const addDays = (key, count) => new Date(midnight(key) + count * DAY).toISOString().slice(0, 10);
export const weekday = key => new Date(midnight(key)).getUTCDay();
export const dateText = key => Number(key.slice(5,7)) + '월 ' + Number(key.slice(8)) + '일 (' + weekdays[weekday(key)] + ')';
export const monthText = ym => ym.slice(0,4) + '년 ' + Number(ym.slice(5,7)) + '월';
export const validDay = key => typeof key === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(key)
  && Number.isFinite(midnight(key)) && addDays(key, 0) === key;
export const validTime = value => typeof value === 'string' && /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(value);
export const atSeoul = (key, time) => Date.parse(key + 'T' + time + ':00+09:00');
export function moveMonth(ym, step) {
  const d = new Date(midnight(ym + '-01'));
  d.setUTCMonth(d.getUTCMonth() + step);
  return d.toISOString().slice(0,7);
}
function requireThat(ok, message) { if (!ok) throw new Error(message); }
function safeId(value) {
  return typeof value === 'string' && /^[a-zA-Z0-9_-]{1,100}$/.test(value)
    && !['__proto__','constructor','prototype'].includes(value);
}
function validRule(r) {
  return isObject(r) && safeId(r.id) && validDay(r.start) && validDay(r.end)
    && r.start <= r.end && r.start.slice(0,4) === r.end.slice(0,4)
    && typeof r.name === 'string' && r.name.trim() && Object.hasOwn(effects, r.effect);
}
export function validate(s) {
  requireThat(isObject(s) && s.version === 1 && isObject(s.prefs), '지원하지 않는 웹 백업 형식입니다.');
  const p = s.prefs;
  requireThat(['A조','B조'].includes(p.team) && ['주간','야간'].includes(p.baseShift)
    && validDay(p.base) && [p.ds,p.de,p.ns,p.ne,p.wake].every(validTime)
    && p.ds !== p.de && p.ns !== p.ne && typeof p.office === 'boolean'
    && (p.displayName === undefined || (typeof p.displayName === 'string' && p.displayName.trim())), '근무조, 기준일과 근무 시간을 확인해 주세요.');
  requireThat(isObject(s.overrides) && Object.entries(s.overrides).every(([k,v]) => validDay(k) && shifts.includes(v)), '날짜별 근무 변경값을 확인해 주세요.');
  requireThat(isObject(s.ruleChanges) && Object.entries(s.ruleChanges).every(([id,r]) => safeId(id) && (r === null || (validRule(r) && id === r.id))), '회사 달력의 기간과 적용 대상을 확인해 주세요.');
  requireThat(isObject(s.through) && Object.entries(s.through).every(([y,d]) => /^\d{4}$/.test(y) && validDay(d) && d.startsWith(y+'-')), '회사 달력의 확인 완료일을 확인해 주세요.');
  requireThat(Array.isArray(s.events) && s.events.every(e => isObject(e) && safeId(e.id)
    && typeof e.title === 'string' && e.title.trim() && validDay(e.day) && (e.time === '' || validTime(e.time))
    && typeof e.memo === 'string' && (e.lead === null || (e.time && Number.isInteger(e.lead) && e.lead >= 0 && e.lead <= 10080)))
    && new Set(s.events.map(e=>e.id)).size === s.events.length, '개인 일정의 날짜, 시간과 알림을 확인해 주세요.');
  return s;
}
export function roster(seed, state) {
  const p = state.prefs;
  const rules = new Map(Object.values(seed).flatMap(y => y.rules.map(r => [r.id,r])));
  for (const [id,rule] of Object.entries(state.ruleChanges)) {
    if (rule) rules.set(id, rule); else rules.delete(id);
  }
  const byYear = new Map();
  for (const r of rules.values()) {
    const year = r.start.slice(0,4);
    if (!byYear.has(year)) byYear.set(year, []);
    byYear.get(year).push(r);
  }
  const monday = k => midnight(k) - (weekday(k) + 6) % 7 * DAY;
  const anchor = monday(p.base);
  const verifiedThrough = y => state.through[y] || seed[y]?.through || '';
  function info(key) {
    const year = key.slice(0,4);
    const notes = (byYear.get(year) || []).filter(r => r.start <= key && key <= r.end);
    const fx = new Set(notes.map(r => r.effect));
    const evenWeek = Math.abs((monday(key) - anchor) / (7*DAY)) % 2 === 0;
    const opposite = shift => shift === '주간' ? '야간' : '주간';
    const aShift = evenWeek ? p.baseShift : opposite(p.baseShift);
    const regular = p.team === 'A조' ? aShift : opposite(aShift);
    const dayShift = regular === '주간';
    const closed = fx.has('closed') || (fx.has('secondOff') && !dayShift) || (fx.has('officeOff') && p.office);
    const weekendOff = [0,6].includes(weekday(key)) && !fx.has('working');
    const override = state.overrides[key];
    const shift = override || (closed || weekendOff ? '휴무' : regular);
    return {shift, notes, company: closed && shift === '휴무', changed: Boolean(override),
      verified: Boolean(override || key <= verifiedThrough(year))};
  }
  return {info, rules, verifiedThrough};
}
export function workHours(shift, p) {
  if (shift === '휴무') return '출근 없음';
  const [start,end] = shift === '주간' ? [p.ds,p.de] : [p.ns,p.ne];
  return start + ' – ' + (end <= start ? '다음 날 ' : '') + end;
}
export function upcoming(model, prefs, now, limit = 7) {
  const today = dayKey(now), wakes = [];
  let work = null;
  for (let i = 0; i <= 370 && (wakes.length < limit || !work); i++) {
    const key = addDays(today, i);
    const info = model.info(key);
    const start = info.shift === '주간' ? prefs.ds : prefs.ns;
    if (!work && info.shift !== '휴무' && atSeoul(key, start) > now.getTime()) work = {key, start, ...info};
    if (wakes.length < limit && info.verified && info.shift === '주간' && atSeoul(key,prefs.wake) > now.getTime()) wakes.push(key);
  }
  return {work, wakes};
}
export function readBackup(obj, seed) {
  if (obj?.format === 'ShiftMate-Web-2027-v1') return validate(obj.data);
  requireThat(isObject(obj) && isObject(obj.S) && isObject(obj.H) && isObject(obj.E), 'ShiftMate 웹에서 내보낸 JSON 파일을 선택해 주세요.');
  const result = newState(), previous = obj.S;
  for (const k of ['team','base','baseShift','ds','de','ns','ne','wake']) if (previous[k]) result.prefs[k] = previous[k];
  // The old web app used the team name only as a label. Its reference shift belonged to that team.
  if (typeof result.prefs.team === 'string' && !['A조','B조'].includes(result.prefs.team.trim())) {
    if (result.prefs.team.trim()) result.prefs.displayName = result.prefs.team.trim();
    result.prefs.team = 'A조';
  } else if (typeof result.prefs.team === 'string') result.prefs.team = result.prefs.team.trim();
  if (result.prefs.team === 'B조') result.prefs.baseShift = result.prefs.baseShift === '주간' ? '야간' : '주간';
  for (const [year, holidays] of Object.entries(obj.H)) {
    requireThat(/^\d{4}$/.test(year) && Array.isArray(holidays), '기존 회사 달력 형식을 확인해 주세요.');
    const official = seed[year]?.rules || [];
    const protectedRules = official.filter(r => year !== '2026' || r.start >= '2026-12-01' || r.effect !== 'closed');
    if (year === '2026') for (const r of official) {
      if (r.effect === 'closed' && r.start < '2026-12-01' && !holidays.some(h=>h.start===r.start && h.end===r.end && h.name===r.name)) result.ruleChanges[r.id] = null;
    }
    for (const h of holidays) {
      requireThat(isObject(h) && validDay(h.start) && validDay(h.end) && h.start <= h.end && h.start.startsWith(year+'-') && h.end.startsWith(year+'-') && typeof h.name === 'string' && h.name.trim(), '기존 회사 달력의 날짜를 확인해 주세요.');
      if (official.some(r=>r.start===h.start && r.end===h.end && r.name===h.name)) continue;
      let start = null;
      function add(end) {
        const id = crypto.randomUUID();
        result.ruleChanges[id] = {id, start, end, name:h.name, effect:'closed'};
        start = null;
      }
      for (let day = h.start; day <= h.end; day = addDays(day,1)) {
        if (protectedRules.some(r=>r.start<=day && day<=r.end)) { if (start) add(addDays(day,-1)); }
        else if (!start) start = day;
      }
      if (start) add(h.end);
    }
  }
  for (const [day, list] of Object.entries(obj.E)) {
    requireThat(validDay(day) && Array.isArray(list), '기존 개인 일정의 날짜를 확인해 주세요.');
    for (const e of list) {
      const rem = e.rem ?? e.reminder ?? 'none';
      result.events.push({id:crypto.randomUUID(), day, title:e.title, time:e.time || '', memo:e.memo || '',
        lead:e.time && rem !== 'none' ? Number(rem) : null});
    }
  }
  return validate(result);
}
export function eventCalendar(e) {
  const escape = v => v.replaceAll('\\','\\\\').replaceAll('\r\n','\n').replaceAll('\r','\n').replaceAll('\n','\\n').replaceAll(',','\\,').replaceAll(';','\\;');
  const stamp = ms => new Date(ms).toISOString().replace(/[-:]/g,'').replace(/\.\d{3}/,'');
  const start = e.time ? atSeoul(e.day,e.time) : null;
  const lines = ['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//ShiftMate//Personal Calendar//KO','CALSCALE:GREGORIAN',
    'BEGIN:VEVENT','UID:'+e.id+'@shiftmate.local','DTSTAMP:'+stamp(Date.now()),
    e.time ? 'DTSTART:'+stamp(start) : 'DTSTART;VALUE=DATE:'+e.day.replaceAll('-',''),
    e.time ? 'DTEND:'+stamp(start+3600000) : 'DTEND;VALUE=DATE:'+addDays(e.day,1).replaceAll('-',''),
    'SUMMARY:'+escape(e.title),'DESCRIPTION:'+escape(e.memo)];
  if (e.time && e.lead !== null) lines.push('BEGIN:VALARM','ACTION:DISPLAY','TRIGGER:-PT'+e.lead+'M','DESCRIPTION:'+escape(e.title),'END:VALARM');
  lines.push('END:VEVENT','END:VCALENDAR');
  const encoder = new TextEncoder();
  return lines.map(line => {
    let out = '', bytes = 0;
    for (const ch of line) {
      const length = encoder.encode(ch).length;
      if (bytes + length > 75) { out += '\r\n '; bytes = 1; }
      out += ch; bytes += length;
    }
    return out;
  }).join('\r\n')+'\r\n';
}
