from playwright.sync_api import sync_playwright
from pathlib import Path
s=(Path(__file__).resolve().parent.parent / 'ritm/index.html').read_text()
a=s.index('// Foreground-only update scheduler.');z=s.index("$('r2UpdateCheck').onclick",a);scheduler=s[a:z]
assert 'setTimeout(()=>runAutomaticUpdateCheck(false),1200)' in s
fixture='''<html><body><div id="r2UpdateDialog"></div><div id="aiView"></div><input id="r2Question"><p id="r2UpdateStatus"></p><script>
let update=null,updateCheckPending=null; const GH_SEEN_KEY='ritm-github-release-seen-v2';
window.requests=[];window.releaseVersion='3.9.13';window.fakeHidden=false;
Object.defineProperty(document,'hidden',{configurable:true,get:()=>window.fakeHidden});
const $=id=>document.getElementById(id);
function currentVersion(){return '3.9.13'}
function versionCompare(a,b){let x=a.split('.').map(Number),y=b.split('.').map(Number);for(let i=0;i<3;i++)if(x[i]!==y[i])return x[i]>y[i]?1:-1;return 0}
async function githubReleases(){window.requests.push(Date.now());return {version:window.releaseVersion}}
function githubRelease(raw){return raw}
function showUpdate(r){update=r;document.querySelector('#r2UpdateDialog').classList.add('open');window.shown=r.version}
''' + scheduler + '''\nsetTimeout(()=>runAutomaticUpdateCheck(false),1200);</script></body></html>'''
with sync_playwright() as p:
 b=p.chromium.launch(args=['--single-process','--no-zygote','--disable-dev-shm-usage']);pg=b.new_page();errors=[];pg.on('pageerror',lambda e:errors.append(str(e)));pg.clock.install(time=1700000000000);pg.set_content(fixture,wait_until='domcontentloaded',timeout=25000)
 pg.clock.run_for(1200);r=pg.evaluate('requests');assert len(r)==1,r;print('PASS initial check at 1.2s')
 pg.evaluate("window.releaseVersion='3.9.14'");pg.clock.run_for(118800);r=pg.evaluate('requests');assert len(r)==2 and 117000 <= r[1]-r[0] <= 120000 and pg.evaluate('shown')=='3.9.14',r;print('PASS first 120s tick, 118.8s after startup; newer release displayed')
 pg.clock.run_for(120000);r=pg.evaluate('requests');assert len(r)==3 and 119000 <= r[2]-r[1] <= 121000,r;print('PASS next tick after 120 seconds')
 pg.evaluate("window.fakeHidden=true;window.ritmUpdateSetForeground(false);document.dispatchEvent(new Event('visibilitychange'))");pg.clock.run_for(240000);assert len(pg.evaluate('requests'))==3;print('PASS no requests while background for 4 minutes')
 pg.evaluate("window.fakeHidden=false;window.ritmUpdateSetForeground(true);document.dispatchEvent(new Event('visibilitychange'))");pg.clock.run_for(1);r=pg.evaluate('requests');assert len(r)==4,r;print('PASS immediate resume, only one request')
 assert not errors,errors;print('PASS no page errors; request intervals (ms):',[r[i]-r[i-1] for i in range(1,len(r))]);b.close()
