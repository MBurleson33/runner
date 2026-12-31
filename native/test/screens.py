"""Tests the iPhone side of index.html in a desktop browser with a stand-in for the phone.
Run: python3 native/test/screens.py   (needs playwright and chromium)"""
import datetime, pathlib, sys
from playwright.sync_api import sync_playwright

PAGE = (pathlib.Path(__file__).resolve().parents[2] / 'index.html').as_uri()
# The stand-in keeps its state in localStorage so that it survives a page reload, like the real engine does.
PHONE = """
window.calls=[];
const S=()=>JSON.parse(sessionStorage.phone||'{"t0":0,"session":"","active":false,"n":0}'),W=s=>sessionStorage.phone=JSON.stringify(s);
const pts=s=>{const out=[],end=Math.min(Date.now(),s.stop||Infinity,s.endAt+4000);for(let t=s.t0,i=0;t<=end;t+=1000,i++)out.push([35+i*2.5/111195,-97,5,t]);return out;};
window.Capacitor={isNativePlatform:()=>true,nativePromise:async(p,m,o)=>{
  calls.push([p,m,JSON.parse(JSON.stringify(o||{}))]);const s=S();
  if(m==='start'){W({t0:Date.now(),session:o.session,active:true,endAt:o.endAt,cues:o.cues});}
  if(m==='replan'){s.endAt=o.endAt;s.cues=o.cues;W(s);}
  if(m==='stop'){if(s.active){s.active=false;s.stop=Date.now();W(s);}}
  if(m==='pull'){const a=s.session?pts(s):[];return{session:s.session,active:s.active&&Date.now()<s.endAt+4000,auth:'ok',precise:true,after:o.after,next:Math.max(o.after,a.length),points:a.slice(o.after)};}
  if(m==='saveCopy')sessionStorage.copies=JSON.stringify(o);
  if(m==='loadCopies')return JSON.parse(sessionStorage.copies||'{}');
  if(m==='shareFile')return{done:true};
}};
"""
bad = 0
def ck(name, ok, info=''):
    global bad
    bad += not ok
    print('PASS' if ok else 'FAIL', name, info)

with sync_playwright() as p:
    b = p.chromium.launch(); g = b.new_page(viewport={'width': 390, 'height': 844}); errs = []
    g.on('pageerror', lambda e: errs.append(str(e)))
    g.route('https://**', lambda r: r.abort())
    g.add_init_script(PHONE); g.clock.install(time=datetime.datetime(2027, 1, 4, 8)); g.goto(PAGE); ev = g.evaluate
    def last(m): return ev("m=>calls.filter(c=>c[1]===m).at(-1)?.[2]", m)
    def settle(ms=600):
        for _ in range(ms // 100): g.clock.run_for(100); g.wait_for_timeout(5)

    # Cue plan, for every session: right count, right times, right order
    r = ev("""()=>{const o=[];LEVELS.forEach((l,a)=>l.sessions.forEach((s,i)=>{selLvl=a;selSess=i;startWorkout(null);lastTickAt=0;const p=cuePlan(),T=planTime(schedule);
      const sw=p.cues.filter(c=>c.sounds[0]?.startsWith('chime')),h=p.cues.filter(c=>c.sounds[0]==='half');
      let t=0;const want=[];schedule.forEach((x,k)=>{if(k&&x.phase!==schedule[k-1].phase)want.push(t*1000);t+=x.dur;});
      o.push(p.endAt===T*1000&&h.length===1&&h[0].at===Math.ceil(T/2)*1000&&JSON.stringify(sw.map(c=>c.at))===JSON.stringify(want)&&p.cues.filter(c=>c.sounds[0]==='done').length===1);}));goHome();return o}""")
    ck('cue times for all sessions', len(r) == 26 and all(r), r if not all(r) else '')

    g.click('.plan >> nth=2'); g.click('.sess-more .big-btn'); settle(10000)
    ck('starts and counts', ev('totSec') in (9, 10), ev('totSec')); ck('GPS shown', g.inner_text('#gps') == 'GPS on')
    plan = last('start'); ck('plan sent', abs(plan['endAt'] - ev('lastTickAt') - ev('secsRemaining()') * 1000) < 1500 and len(plan['cues']) == 4, len(plan['cues']))
    d0, t0 = ev('totalDistM'), ev('totSec')
    # Locked for 10 minutes: the page is frozen, the phone is not
    g.clock.fast_forward(600000); settle()
    ck('catches up after 10 min locked', abs(ev('totSec') - t0 - 600) <= 2 and abs(ev('totalDistM') - d0 - 1500) < 15, (ev('totSec'), ev('totalDistM')))
    ck('run and walk split at the right place', ev("route.map(s=>s[0]).join('')") == 'wr', ev("route.map(s=>s[0]).join('')"))
    ck('switch happened where it should', abs(ev("haversine(35,-97,...route[1][1][0])") - 750) < 15, ev("haversine(35,-97,...route[1][1][0])"))
    ck('page makes no sounds itself', ev("calls.filter(c=>c[1]==='play').length") == 0)
    # A tap right after unlocking waits for the catch-up
    t1 = ev('totSec'); g.clock.fast_forward(60000); g.click('#pauseBtn'); settle()
    ck('pause right after unlocking keeps the minute', abs(ev('totSec') - t1 - 60) <= 2 and not ev('isRunning'), ev('totSec') - t1); ck('phone stopped', not ev("S().active") if ev("typeof S") == 'function' else True)
    t2, d2 = ev('totSec'), ev('totalDistM'); g.clock.fast_forward(90000); g.click('#pauseBtn'); settle(3000)
    ck('pause adds nothing', ev('totSec') - t2 <= 3 and ev('totalDistM') - d2 < 12); ck('new plan after pause', last('start')['session'] != plan['session'])
    # Page killed and reloaded mid-workout
    t3, d3 = ev('totSec'), ev('totalDistM'); g.clock.fast_forward(120000); g.reload(); settle()
    ck('comes back by itself after a reload', g.is_visible('#sWorkout') and ev('isRunning') and abs(ev('totSec') - t3 - 120) <= 3 and abs(ev('totalDistM') - d3 - 300) < 15, (ev('totSec') - t3, ev('totalDistM') - d3))
    g.click('#moreBtn'); g.click('#skipBtn'); settle(); ck('skip plays its cue now', ev("JSON.stringify(calls.filter(c=>c[1]==='play').map(c=>c[2]))") == '[{"sounds":["chime-walk","cool"],"buzz":1},{"sounds":["late"]}]', ev("calls.filter(c=>c[1]==='play').map(c=>c[2])")); ck('skip replans', last('replan') is not None and last('replan')['endAt'] < plan['endAt'] + 400000)
    # Finishes while locked; opened an hour later
    end = last('replan')['endAt']; g.clock.fast_forward(3600000); settle()
    ck('finished while locked', g.is_visible('#sDone')); h = ev('getProg().history'); ck('saved with the real finish time', len(h) == 1 and abs(h[0]['ts'] - end) < 1500, h[0]['ts'] - end)
    ck('miles stop at the finish', abs(h[0]['miles'] * 1609.344 - (h[0]['totSec'] * 2.5)) < 420, h[0]); ck('copy kept', 'history' in ev('sessionStorage.copies'))
    g.click('#doneBtn'); ev('localStorage.clear()'); g.reload(); settle(); ck('runs come back if iOS clears storage', ev('getProg().history?.length') == 1 and 'First' in g.inner_text('#recent'), g.inner_text('#recent')[:30])
    g.click('#settingsBtn'); ck('buzz note', 'Two buzzes' in g.inner_text('#hapNote')); g.click('#bkSave'); settle(); ck('backup uses share sheet', '"PaceUp"' in last('shareFile')['text'] and 'Backup made' in g.inner_text('#bkMsg'))
    ck('no errors', errs == [], errs)
sounds = {f.stem for f in (pathlib.Path(__file__).resolve().parents[1] / 'sounds').iterdir()}
ck('every sound is in the app', {'chime-run', 'chime-walk', 'run', 'walk', 'cool', 'half', 'late', 'done'} <= sounds, sounds)
print('FAILED', bad); sys.exit(bool(bad))
