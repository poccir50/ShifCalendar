import assert from 'node:assert/strict';
import test from 'node:test';
import {readFile} from 'node:fs/promises';
import {addDays, atSeoul, dayKey, eventCalendar, newState, readBackup, roster, upcoming, validate, workHours} from '../2027/model.mjs';

const seed = JSON.parse(await readFile(new URL('../2027/calendar.json',import.meta.url),'utf8'));

test('2027 A-team shifts and company exceptions', () => {
  const calendar = roster(seed,newState());
  const counts = {주간:0, 야간:0, 휴무:0};
  const monthly = Array(12).fill(0);
  for (let key='2027-01-01';key<'2028-01-01';key=addDays(key,1)) {
    const info=calendar.info(key);
    assert.ok(info.verified);
    counts[info.shift]++;
    if (info.shift==='주간') monthly[Number(key.slice(5,7))-1]++;
  }
  assert.deepEqual(counts,{주간:123,야간:113,휴무:129});
  assert.deepEqual(monthly,[10,7,10,10,9,12,12,10,10,9,12,12]);
  for (const [key,shift] of Object.entries({'02-05':'휴무','04-05':'주간','05-25':'야간','08-05':'휴무','09-13':'휴무','12-31':'주간'})) {
    assert.equal(calendar.info('2027-'+key).shift,shift,key);
  }
  assert.equal(calendar.info('2028-01-03').verified,false);
});

test('next wake uses Seoul time even under another device timezone', () => {
  const state=newState(), calendar=roster(seed,state);
  const at=t=>new Date(atSeoul('2027-01-11',t));
  assert.equal(dayKey(new Date('2027-01-10T15:00:00Z')),'2027-01-11');
  assert.equal(upcoming(calendar,state.prefs,at('04:49'),1).wakes[0],'2027-01-11');
  assert.equal(upcoming(calendar,state.prefs,at('04:50'),1).wakes[0],'2027-01-12');
  assert.equal(upcoming(calendar,state.prefs,at('04:50'),1).work.start,'06:45');
  assert.equal(workHours('야간',state.prefs),'15:35 – 다음 날 00:20');
});

test('A/B rotation, a shift override, a user company rule and reviewed dates', () => {
  const state=newState(); state.prefs.team='B조';
  assert.equal(roster(seed,state).info('2027-02-05').shift,'주간');
  state.prefs.team='A조'; state.overrides['2027-01-11']='야간';
  const rule={id:'leave',name:'회사 휴무',effect:'closed',start:'2027-01-12',end:'2027-01-12'};
  state.ruleChanges.leave=rule;
  assert.equal(upcoming(roster(seed,validate(state)),state.prefs,new Date(atSeoul('2027-01-10','20:00')),1).wakes[0],'2027-01-13');
  state.through['2028']='2028-01-05';
  assert.equal(roster(seed,validate(state)).info('2028-01-05').verified,true);
});

test('legacy backups preserve schedules and official conditional holidays', () => {
  const old={S:{team:'B조',baseShift:'야간'},H:{'2027':[{name:'연차',start:'2027-04-05',end:'2027-04-06'}]},E:{'2027-01-11':[{title:'치과',time:'18:30',rem:'30',memo:'예약'}]}};
  const data=readBackup(old,seed),calendar=roster(seed,data);
  assert.equal(data.prefs.baseShift,'주간');
  assert.equal(calendar.info('2027-04-05').shift,'야간');
  assert.equal(calendar.info('2027-04-06').shift,'휴무');
  assert.equal(data.events[0].lead,30);
  assert.deepEqual(readBackup({format:'ShiftMate-Web-2027-v1',data},seed),data);
  const custom=readBackup({S:{team:'현장조',baseShift:'야간'},H:{},E:{}},seed);
  assert.equal(custom.prefs.displayName,'현장조');
  assert.equal(roster(seed,custom).info('2026-08-10').shift,'야간');
  assert.throws(()=>validate({...data,overrides:{'2027-02-29':'주간'}}));
});

test('calendar export carries event alarms, folded UTF-8, and exclusive all-day ends', () => {
  const e={id:'test-1',title:'진료'.repeat(50),day:'2027-01-11',time:'18:30',memo:'첫째, 둘째\n예약',lead:30};
  const text=eventCalendar(e);
  assert.ok(text.includes('DTSTART:20270111T093000Z\r\n'));
  assert.ok(text.includes('TRIGGER:-PT30M'));
  assert.ok(text.split('\r\n').every(line=>Buffer.byteLength(line)<=75));
  const allDay=eventCalendar({...e,time:'',lead:null});
  assert.ok(allDay.includes('DTEND;VALUE=DATE:20270112'));
  assert.ok(!allDay.includes('VALARM'));
});
