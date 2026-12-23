// Draws the link preview of the landing page (docs/site/assets/og.png, 1200 x 630) from the raw store pictures.
//   node scripts/screenshots/og.mjs
// Needs Playwright with Chromium and the font JetBrains Mono.
import {createRequire} from 'module';import {readFileSync} from 'fs';
const {chromium}=createRequire(import.meta.url)('playwright');
const data=(file,type)=>`data:image/${type};base64,`+readFileSync(file).toString('base64');
const shot=name=>data(`docs/screenshots/2.0/raw/iphone/${name}.jpg`,'jpeg');

const browser=await chromium.launch(),tab=await browser.newPage({viewport:{width:1200,height:630}});
await tab.setContent(`<style>*{margin:0;box-sizing:border-box}
body{width:1200px;height:630px;overflow:hidden;position:relative;font-family:"JetBrains Mono";background:radial-gradient(70% 90% at 78% 40%,#5af3ff33,transparent 70%),radial-gradient(60% 80% at 10% 100%,#ff4fc826,transparent 70%),#05060c}
.text{position:absolute;left:64px;top:92px}
.icon{width:104px;border-radius:24px;box-shadow:0 0 50px #5af3ff55}
h1{font-size:74px;font-weight:800;font-style:italic;line-height:1.02;letter-spacing:-2px;color:#fff;margin-top:30px;text-shadow:0 0 36px #5af3ff}
h1 span{color:#5af3ff}p{font-size:32px;font-weight:700;color:#ffd23f;margin-top:26px;line-height:1.3}
small{display:block;font-size:23px;font-weight:700;color:#ff4fc8;margin-top:22px}
.phone{position:absolute;width:300px;border-radius:38px;border:3px solid;transform:rotate(var(--turn))}
</style><div class="text"><img class="icon" src="${data('docs/site/assets/icon.png','png')}"><h1>GRID_<br><span>BREAKER</span></h1>
<p>Draw one line.<br>Break the core.</p><small>No ads. Nothing to buy.</small></div>
<img class="phone" style="left:850px;top:70px;--turn:7deg;border-color:#ff4fc8aa;box-shadow:0 0 80px #ff4fc855" src="${shot('boss-hydra')}">
<img class="phone" style="left:590px;top:28px;--turn:-5deg;border-color:#5af3ffaa;box-shadow:0 0 90px #5af3ff66" src="${shot('breach-line')}">`);
await tab.evaluate(()=>Promise.all([document.fonts.ready,...[...document.images].map(i=>i.decode())]));
await tab.screenshot({path:'docs/site/assets/og.png'});
await browser.close();
