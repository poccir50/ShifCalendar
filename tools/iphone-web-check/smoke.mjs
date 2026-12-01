import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {once} from 'node:events';
import {setTimeout as delay} from 'node:timers/promises';
import {webkit, devices} from 'playwright';

const url = 'http://127.0.0.1:9000/2027/';
const browser = await webkit.launch();
const server=spawn('python3',['-m','http.server','9000','--bind','127.0.0.1'],{cwd:new URL('../../',import.meta.url),stdio:'ignore'});
const stopped=once(server,'exit');
try {
  for (let attempt=0;attempt<40;attempt++) {
    if (await fetch(url).then(r=>r.ok).catch(()=>false)) break;
    await delay(100);
  }
  const context = await browser.newContext({...devices['iPhone 14 Pro'], locale:'ko-KR', timezoneId:'Asia/Seoul'});
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  await page.goto(url+'?date=2027-01-11');
  const btn = name => page.getByRole('button',{name,exact:true});
  await btn('1월 11일 (월) 주간').waitFor();
  for (const width of [320,390,430]) {
    await page.setViewportSize({width,height:844});
    const layout = await page.evaluate(()=>({
      overflow:document.documentElement.scrollWidth>innerWidth,
      navPosition:getComputedStyle(document.querySelector('.tabs')).position,
      days:document.querySelectorAll('#grid .day-cell').length,
      labelsFit:[...document.querySelectorAll('#grid .shift')].every(label=>
        label.getBoundingClientRect().width <= label.parentElement.getBoundingClientRect().width)
    }));
    assert.deepEqual(layout,{overflow:false,navPosition:'fixed',days:31,labelsFit:true});
  }
  await btn('다음 달').click();
  await btn('2월 5일 (금) 회사휴무').click();
  await page.getByRole('dialog').getByText('설 연휴 전일 · 2직 휴무').waitFor();
  await btn('닫기').click();
  await btn('이전 달').click();
  await btn('1월 11일 (월) 주간').click();
  let dialog=page.getByRole('dialog');
  await dialog.getByRole('button',{name:'추가', exact:true}).click();
  await page.getByLabel('일정 이름').fill('저장 점검');
  await page.getByLabel('시간 (선택)').fill('18:30');
  await page.getByLabel('사전 알림').selectOption('30');
  await btn('일정 저장').click();
  await btn('일정').click();
  const savedEvent=page.getByRole('region',{name:'개인 일정'}).getByRole('button',{name:/저장 점검/});
  await savedEvent.waitFor();
  await page.reload();
  await savedEvent.waitFor();
  await btn('알람').click();
  assert.match(await page.getByRole('link',{name:'A조 근무표 구독'}).getAttribute('href'),/^webcal:/);
  await page.evaluate(async()=>{await navigator.serviceWorker.ready;});
  await page.waitForFunction(()=>Boolean(navigator.serviceWorker.controller));
  const cached = await page.evaluate(async()=>Boolean(await caches.match(new URL('index.html',location.href).href)));
  assert.ok(cached,'the home-screen page was cached');
  // Stop the origin and start a new browser tab, as on a later home-screen launch.
  server.kill('SIGTERM');
  await stopped;
  await assert.rejects(fetch(url));
  await page.close();
  const reopened=await context.newPage();
  reopened.on('pageerror',e=>errors.push(e.message));
  await reopened.goto(url+'?date=2027-01-11#alarms');
  await reopened.getByRole('heading',{name:'기상 알람'}).waitFor();
  await reopened.getByRole('button',{name:'캘린더',exact:true}).click();
  await reopened.getByRole('button',{name:/1월 11일 .*주간.*개인 일정/}).waitFor();
  await reopened.emulateMedia({colorScheme:'dark'});
  const dark = await reopened.evaluate(()=>getComputedStyle(document.body).backgroundColor);
  assert.equal(dark,'rgb(16, 22, 36)');
  assert.deepEqual(errors,[]);
  console.log('PASS · three iPhone widths, company exceptions, persistent events, Clock subscription, offline relaunch and dark mode');
} finally {
  if (server.exitCode===null && !server.signalCode) server.kill('SIGTERM');
  await browser.close();
}
