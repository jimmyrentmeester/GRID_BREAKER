// Puts a headline above the raw pictures of capture.sh, at the exact sizes of the App Store.
//   node scripts/screenshots/frame.mjs [raw folder] [output folder]
// Needs Playwright with Chromium and the font JetBrains Mono. Prints what is missing.
import {createRequire} from 'module';import {existsSync,mkdirSync,readFileSync} from 'fs';import {join,resolve} from 'path';
const {chromium}=createRequire(import.meta.url)('playwright');
const RAW=resolve(process.argv[2]??'docs/screenshots/2.0/raw'),OUT=resolve(process.argv[3]??'docs/screenshots/2.0');

// In store order. Search results show the first ones, so those two explain the whole game.
const SHOTS=[
 ['01-line','breach-line','ONE LINE.','Draw it through the daemons','#5af3ff'],
 ['02-blast','breach-blast','LET GO.','Your whole line hits the core','#ffd23f'],
 ['03-boss','boss-hydra','FOUR BOSSES.','Twelve jobs, each with its own rule','#ff4fc8'],
 ['04-exploits','breach-draft','PICK AN EXPLOIT.','Twelve to stack, no two runs alike','#5af3ff'],
 ['05-fever','breach-fever','CATCH FEVER.','Long lines heat up the grid','#ffd23f'],
 ['06-daily','daily','A RULE A DAY.','One run, the same for everyone','#ff4fc8'],
 ['07-style','cosmetics','MAKE IT YOURS.','Earned by playing, never for money','#ffd23f'],
 ['08-free','menu','NOTHING TO BUY.','No ads, no account, plays offline','#5af3ff']];
// The draft is small on an iPad, so another boss takes its place there.
const IPAD={'04-exploits':['04-weapon','boss-argus','STEAL THEIR WEAPON.','Every boss leaves one behind','#5af3ff']};
const SIZES={iphone:{w:1320,h:2868,shot:.85,bottom:-2,head:122,sub:52,top:150,radius:92},ipad:{w:2064,h:2752,shot:.80,bottom:0,head:150,sub:62,top:140,radius:56}};

const page=(s,[, ,head,sub,tint],src)=>`<style>*{margin:0;box-sizing:border-box}
body{width:${s.w}px;height:${s.h}px;overflow:hidden;background:radial-gradient(120% 60% at 50% 0,${tint}2e,transparent 70%),#05060c;font-family:"JetBrains Mono";text-align:center;position:relative}
h1{font-size:${s.head}px;font-weight:800;letter-spacing:-2px;color:#fff;padding-top:${s.top}px;line-height:1.1;text-shadow:0 0 46px ${tint},0 0 12px ${tint}99}
p{font-size:${s.sub}px;font-weight:700;color:${tint};margin-top:22px;letter-spacing:-1px}
img{position:absolute;left:50%;bottom:${s.bottom}%;width:${s.shot*100}%;transform:translateX(-50%);border-radius:${s.radius}px;border:4px solid ${tint}88;box-shadow:0 0 120px ${tint}44}</style>
<h1>${head}</h1><p>${sub}</p><img src="${src}">`;

const browser=await chromium.launch();let missing=0;
for(const [kind,size] of Object.entries(SIZES)){
 const tab=await browser.newPage({viewport:{width:size.w,height:size.h}}),dir=join(OUT,kind);mkdirSync(dir,{recursive:true});
 for(const shot of SHOTS.map(s=>kind==='ipad'&&IPAD[s[0]]||s)){const file=join(RAW,kind,shot[1]+'.jpg');
  if(!existsSync(file)){missing++;console.log('missing',file);continue}
  await tab.setContent(page(size,shot,'data:image/jpeg;base64,'+readFileSync(file).toString('base64')));
  await tab.evaluate(()=>Promise.all([document.fonts.ready,document.querySelector('img').decode()]));
  const wide=await tab.evaluate(()=>[...document.querySelectorAll('h1,p')].some(e=>{const r=document.createRange();r.selectNodeContents(e);
   return r.getClientRects().length>1||r.getBoundingClientRect().width>innerWidth-100}));
  if(wide)console.log('text too wide',kind,shot[0]);
  await tab.screenshot({path:join(dir,shot[0]+'.jpg'),type:'jpeg',quality:94})}
 await tab.close()}
await browser.close();console.log(missing?missing+' missing':'complete');
