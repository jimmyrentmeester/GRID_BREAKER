// Draws the picture of every achievement: a neon scene in the ring of its severity.
//   node scripts/badges/badges.mjs            1024 px for Game Center, 384 px for the app, one overview
//   node scripts/badges/badges.mjs --sheet F  only the overview, to F
// Needs Playwright with Chromium. The list itself is read from Core/Models/Charge.swift.
import {createRequire} from 'node:module';import {readFileSync,writeFileSync,mkdirSync,existsSync} from 'node:fs';import {dirname,join} from 'node:path';import {fileURLToPath} from 'node:url';
const {chromium}=createRequire(import.meta.url)('playwright');
const root=join(dirname(fileURLToPath(import.meta.url)),'../..'),swift=readFileSync(join(root,'App/GRID_BREAKER/Core/Models/Charge.swift'),'utf8');
export const LIST=[...swift.matchAll(/Charge\(id: "(\w+)", chapter: \.(\w+), severity: \.(\w+), title: "([^"]+)",\s*text: "([^"]+)"/g)].map(([,id,chapter,severity,title,text])=>({id,chapter,severity,title,text:text.replace(/\\\(([\d_]+)\.formatted\(\)\)/,(_,n)=>(+n.replace(/_/g,'')).toLocaleString('en-US'))}));

const C={cyan:'#33f2ff',pink:'#ff33cc',gold:'#ffd140',red:'#ff2e4d',violet:'#9d6bff',green:'#4dff8f',ice:'#bfe6ff',orange:'#ff8a2b',white:'#ffffff'};
const TINT={depth:C.cyan,line:C.pink,takedown:C.orange,jobs:C.violet,gear:C.gold,classic:C.green,sealed:C.ice};
const f=n=>+n.toFixed(1),pol=(r,a,x=0,y=0)=>[f(x+r*Math.cos(a)),f(y+r*Math.sin(a))],pts=a=>a.map(p=>p.map(f).join(',')).join(' '),range=n=>[...Array(n).keys()];
const glow=(s,g='g')=>`<g filter="url(#${g})">${s}</g>`;
// A hot white core in a coloured halo, like the line in the game.
const wire=(p,c,w=16,close=false)=>{const t=close?'polygon':'polyline',a=`points="${pts(p)}" fill="none" stroke-linejoin="round" stroke-linecap="round"`;
 return glow(`<${t} ${a} stroke="${c}" stroke-width="${w}"/>`,'G')+`<${t} ${a} stroke="${c}" stroke-width="${w}"/><${t} ${a} stroke="#fff" stroke-width="${w*.42}"/>`};
const path=(d,c,{w=12,fill='none',o=.22}={})=>glow(`<path d="${d}" fill="${fill}" fill-opacity="${o}" stroke="${c}" stroke-width="${w}" stroke-linejoin="round" stroke-linecap="round"/>`)+`<path d="${d}" fill="none" stroke="#fff" stroke-opacity=".75" stroke-width="${w*.25}" stroke-linejoin="round" stroke-linecap="round"/>`;
// A daemon: a cut crystal with a lit upper left.
const gem=(x,y,r,c,hot=.0)=>{const T=[x,y-r],R=[x+r*.8,y-r*.08],B=[x,y+r],L=[x-r*.8,y-r*.08],M=[x-r*.12,y+r*.16];
 const face=(p,o)=>`<polygon points="${pts(p)}" fill="${c}" fill-opacity="${o}"/>`;
 return glow(`<polygon points="${pts([T,R,B,L])}" fill="#05060d" stroke="${c}" stroke-width="${Math.max(4,r*.09)}" stroke-linejoin="round"/>`)+face([T,L,M],.62+hot*.3)+face([T,R,M],.34+hot*.3)+face([L,B,M],.22+hot*.3)+face([R,B,M],.12+hot*.3)
  +`<path d="M${pts([T])}L${pts([M])}L${pts([B])}M${pts([L])}L${pts([M])}L${pts([R])}" stroke="#fff" stroke-opacity=".6" stroke-width="${Math.max(1.5,r*.03)}" fill="none"/>`};
const wall=(x,y,r)=>{const o=range(8).map(i=>pol(r,Math.PI/8+i*Math.PI/4,x,y)),k=r*.36;return glow(`<polygon points="${pts(o)}" fill="${C.red}" fill-opacity=".28" stroke="${C.red}" stroke-width="${r*.13}" stroke-linejoin="round"/>`)+`<path d="M${x-k},${y-k}L${x+k},${y+k}M${x+k},${y-k}L${x-k},${y+k}" stroke="#fff" stroke-width="${r*.17}" stroke-linecap="round"/>`};
const lane=(x,w=26)=>glow(`<rect x="${x-w/2}" y="-420" width="${w}" height="840" fill="${C.red}"/>`,'G')+`<rect x="${x-w/2}" y="-420" width="${w}" height="840" fill="${C.red}"/><rect x="${x-w*.16}" y="-420" width="${w*.32}" height="840" fill="#fff"/>`;
const flame=(x,y,s,c=C.gold)=>{const d=`M${x},${y-170*s}C${x+30*s},${y-95*s} ${x+120*s},${y-40*s} ${x+112*s},${y+62*s}C${x+106*s},${y+140*s} ${x+50*s},${y+170*s} ${x},${y+170*s}C${x-56*s},${y+170*s} ${x-112*s},${y+132*s} ${x-110*s},${y+50*s}C${x-108*s},${y}, ${x-70*s},${y-22*s} ${x-62*s},${y-72*s}C${x-38*s},${y-52*s} ${x-30*s},${y-30*s} ${x-24*s},${y-8*s}C${x-4*s},${y-50*s} ${x+6*s},${y-110*s} ${x},${y-170*s}Z`;
 return path(d,C.orange,{w:14*s,fill:c,o:.45})+`<path d="M${x+4*s},${y-20*s}C${x+18*s},${y+22*s} ${x+58*s},${y+48*s} ${x+50*s},${y+98*s}C${x+44*s},${y+140*s} ${x-44*s},${y+144*s} ${x-50*s},${y+96*s}C${x-54*s},${y+60*s} ${x-8*s},${y+40*s} ${x+4*s},${y-20*s}Z" fill="#fff" fill-opacity=".88"/>`};
const num=(t,c,s=300,y=0)=>{const a=`x="-14" y="${y+s*.355}" text-anchor="middle" font-family="DejaVu Sans Mono, Menlo, monospace" font-weight="900" font-size="${s}" letter-spacing="${-s*.06}" transform="skewX(-10)"`;
 return glow(`<text ${a} fill="${c}">${t}</text>`,'G')+`<text ${a} fill="#fff" stroke="${c}" stroke-width="${s*.03}" paint-order="stroke">${t}</text>`};
const star=(x,y,r,c,o=.5)=>path('M'+range(10).map(i=>pol(i%2?r*.44:r,-Math.PI/2+i*Math.PI/5,x,y).join(',')).join('L')+'Z',c,{w:Math.max(5,r*.09),fill:c,o});
const tunnel=(n,c)=>range(n).map(i=>{const k=1-i/n,r=300*Math.pow(k,1.35)+34;return `<rect x="${-r}" y="${-r}" width="${2*r}" height="${2*r}" fill="none" stroke="${c}" stroke-opacity="${f(.95-.6*k+.1)}" stroke-width="${f(3+7*k)}"/>`}).join('');
const deep=(n,c)=>glow(`<g transform="rotate(45)scale(.86)">${tunnel(n,c)}</g>`)+`<circle r="190" fill="#04050c" fill-opacity=".78" filter="url(#soft)"/>`+num(n,c,n>9?270:320);
const snake=(n,cols,step,r)=>{const rows=Math.ceil(n/cols),p=range(n).map(i=>{const y=Math.floor(i/cols),x=i%cols;return[((y%2?cols-1-x:x)-(cols-1)/2)*step,(y-(rows-1)/2)*step]});return wire(p,C.pink,18)+p.map((q,i)=>gem(q[0],q[1],r,i===n-1?C.gold:C.cyan,i/n*.6)).join('')};
const page=(x,y,w,h,c)=>path(`M${x},${y}h${w-50}l50,50v${h-50}h${-w}z`,c,{w:12,fill:c,o:.14}),tick=(x,y,s,c)=>wire([[x-s,y],[x-s*.3,y+s*.7],[x+s,y-s*.8]],c,s*.34);
const siren=(c)=>path('M-120,90V-10a120,120 0 0 1 240,0V90Z',c,{fill:c,o:.5})+path('M-165,90H165V150H-165Z',C.ice,{w:10,fill:C.ice,o:.15})+range(5).map(i=>{const a=Math.PI+(i+.0)*Math.PI/4;return wire([pol(185,a,0,-10),pol(265,a,0,-10)],c,16)}).join('');
const cal=(n)=>path('M-200,-150H200V210H-200Z',C.violet,{fill:C.violet,o:.12})+wire([[-200,-70],[200,-70]],C.violet,10)+[-110,110].map(x=>wire([[x,-195],[x,-120]],C.ice,16)).join('')
 +(n===3?[[-120,70],[0,70],[120,70]].map(p=>gem(...p,58,C.gold,.6)):[[-120,10],[-40,10],[40,10],[120,10],[-80,125],[0,125],[80,125]].map(p=>gem(...p,42,C.gold,.6))).join('');
const chip=c=>path('M-140,-140H140V140H-140Z',c,{w:14,fill:c,o:.2})+range(4).flatMap(i=>{const k=-105+70*i;return[[[k,-150],[k,-215]],[[k,150],[k,215]],[[-150,k],[-215,k]],[[150,k],[215,k]]]}).map(p=>wire(p,c,14)).join('');
const target=(c,r=230)=>[1,.62].map(k=>glow(`<circle r="${r*k}" fill="none" stroke="${c}" stroke-width="13"/>`)).join('')+range(4).map(i=>wire([pol(r*.82,i*Math.PI/2),pol(r*1.22,i*Math.PI/2)],c,14)).join('');
const board=(n,s,lit)=>range(n*n).map(i=>{const x=(i%n-(n-1)/2)*s,y=(Math.floor(i/n)-(n-1)/2)*s,k=s*.4,on=lit(i%n,Math.floor(i/n));return `<rect x="${x-k}" y="${y-k}" width="${2*k}" height="${2*k}" rx="${s*.1}" fill="${on||C.white}" fill-opacity="${on?.55:.05}" stroke="${on||C.green}" stroke-opacity="${on?1:.45}" stroke-width="6"/>`}).join('');
const loop=[[-150,-130],[150,-130],[150,130],[-150,130]];
const tri=(x,y,r)=>path('M'+range(3).map(i=>pol(r,-Math.PI/2+i*2*Math.PI/3,x,y).join(',')).join('L')+'Z',C.orange,{w:r*.12,fill:C.orange,o:.3})+`<path d="M${x},${y-r*.38}V${y+r*.12}M${x},${y+r*.32}v1" stroke="#fff" stroke-width="${r*.15}" stroke-linecap="round"/>`;
const shards=(c,n=9,r0=120,r1=280)=>range(n).map(i=>{const a=i*2.399+.4,r=r0+(r1-r0)*((i*.37)%1),s=20+26*((i*.61)%1);return `<g transform="rotate(${f(i*47)} ${pol(r,a).join(' ')})">${gem(...pol(r,a),s,c,.3)}</g>`}).join('');
const splitGem=(c,b)=>`<g transform="translate(-26,-34)"><clipPath id="a"><polygon points="-400,-400 400,-400 400,-190 -400,250"/></clipPath><g clip-path="url(#a)">${gem(0,0,250,c,.1)}</g></g><g transform="translate(26,34)"><clipPath id="b"><polygon points="-400,400 400,400 400,-190 -400,250"/></clipPath><g clip-path="url(#b)">${gem(0,0,250,c)}</g></g>`+wire([[-380,239],[380,-179]],b,20);

const ART={
 breach1:()=>splitGem(C.cyan,C.pink),
 layer6:()=>deep(6,C.cyan),layer12:()=>deep(12,C.cyan),layer15:()=>deep(15,C.violet),layer18:()=>deep(18,C.gold),
 grid4x4:()=>glow(board(4,132,(x,y)=>x===3||y===3?C.gold:x+y===2?C.cyan:null)),
 clean10:()=>glow([60,105,150,195,240].map((r,i)=>`<path d="M${-r},${60+i*18}V0A${r},${r*1.05} 0 0 1 ${r},0V${120-i*22}" fill="none" stroke="${C.cyan}" stroke-width="18" stroke-linecap="round" stroke-dasharray="${200+i*70} 34"/>`).join('')+`<path d="M0,-5V170" stroke="${C.cyan}" stroke-width="18" stroke-linecap="round"/>`)+wire([[-240,220],[240,-220]],C.pink,24),
 handicap5:()=>tri(0,20,250),
 stripped5:()=>[[0,-150],[150,20],[-150,20],[0,190]].map(p=>tri(...p,118)).join(''),
 firstfever:()=>flame(0,0,1.45),
 feverloop:()=>flame(-150,50,.85)+flame(150,50,.85)+flame(0,-30,1.15),
 loop50:()=>wire(loop,C.pink,20,true)+loop.map((p,i)=>gem(...p,82,i?C.cyan:C.gold,i?0:.5)).join(''),
 clutch25:()=>lane(150,34)+wire([[-250,110],[-110,-60],[40,60]],C.gold,20)+gem(-250,110,72,C.cyan)+gem(-110,-60,72,C.cyan)+gem(40,60,82,C.gold,.6),
 clutch10:()=>[-220,-110,0,110,220].map(x=>`<g opacity=".85">${lane(x,16)}</g>`).join('')+wire([[-330,120],[-220,-130],[-110,120],[0,-130],[110,120],[220,-130],[330,110]],C.gold,24),
 failsafe:()=>path('M0,-250L200,-175V20C200,150 100,220 0,265C-100,220 -200,150 -200,20V-175Z',C.cyan,{w:18,fill:C.cyan,o:.2})+wall(0,-5,105),
 line8:()=>snake(8,3,165,72),line10:()=>snake(10,4,145,64),line12:()=>snake(12,4,145,64),
 oneline:()=>glow(`<circle r="205" fill="${C.cyan}" fill-opacity=".12" stroke="${C.cyan}" stroke-width="16" stroke-dasharray="250 40"/>`)+shards(C.cyan,7,95,190)+wire([[-420,60],[420,-60]],C.gold,34),
 burn6:()=>wire([[0,-245],[235,0],[0,245],[-235,0]],C.pink,20,true)+[[-95,-55],[0,-95],[95,-55],[-95,85],[0,125],[95,85]].map(p=>wall(...p,46)).join('')+flame(0,15,.62)+[[0,-245],[235,0],[0,245],[-235,0]].map(p=>gem(...p,58,C.cyan)).join(''),
 core1:()=>target(C.orange)+gem(0,0,90,C.gold,.5),
 core5:()=>[-165,-55,55,165].map(x=>wire([[x+14,-190],[x-14,190]],C.orange,26)).join('')+wire([[-265,120],[265,-120]],C.gold,30),
 core10:()=>path('M-230,150L-255,-95L-120,20L0,-190L120,20L255,-95L230,150Z',C.gold,{w:18,fill:C.gold,o:.35})+[-140,-47,47,140].map((x,i)=>gem(x,212,44,[C.cyan,C.green,C.gold,C.ice][i],.4)).join('')+[[-255,-110],[0,-205],[255,-110]].map(p=>gem(...p,38,C.white,.6)).join(''),
 argus:()=>path('M-290,0C-150,-190 150,-190 290,0C150,190 -150,190 -290,0Z',C.cyan,{w:18,fill:C.cyan,o:.12})+glow(`<circle r="112" fill="${C.cyan}" fill-opacity=".45" stroke="${C.cyan}" stroke-width="14"/>`,'G')+`<circle r="112" fill="${C.cyan}" fill-opacity=".3"/><ellipse rx="26" ry="88" fill="#04050c"/><circle cx="-42" cy="-46" r="20" fill="#fff"/>`+range(5).map(i=>wire([pol(215,-Math.PI*.8+i*Math.PI*.15,0,0),pol(265,-Math.PI*.8+i*Math.PI*.15,0,0)],C.cyan,12)).join(''),
 hydra:()=>range(3).map(i=>{const s=i-1,p=[[s*20,40],[s*95,-60],[s*120+(i===1?22:0),-150],[s*170,-215]];return wire(p,C.green,26)+gem(...p[3],56,C.green,.5)}).join('')+path('M0,250C-190,120 -190,-10 -95,-22C-40,-28 -8,10 0,40C8,10 40,-28 95,-22C190,-10 190,120 0,250Z',C.red,{w:15,fill:C.red,o:.5}),
 midas:()=>glow(`<circle r="235" fill="${C.gold}" fill-opacity=".16" stroke="${C.gold}" stroke-width="24"/><circle r="165" fill="none" stroke="${C.gold}" stroke-width="8"/>`)+range(12).map(i=>`<circle cx="${pol(200,i*Math.PI/6)[0]}" cy="${pol(200,i*Math.PI/6)[1]}" r="10" fill="#fff"/>`).join('')+range(3).map(i=>wire([pol(120,i*Math.PI/3+.3),pol(120,i*Math.PI/3+Math.PI+.3)],C.gold,22)).join('')+gem(0,0,64,C.white,.7),
 zero:()=>range(6).map(i=>{const a=i*Math.PI/3-Math.PI/2;return wire([[0,0],pol(265,a)],C.ice,18)+[150,210].map(r=>wire([pol(r+44,a-.26),pol(r,a),pol(r+44,a+.26)],C.ice,12)).join('')}).join('')+`<circle r="105" fill="#04050c" fill-opacity=".75" filter="url(#soft)"/>`+flame(0,-6,.72),
 alert1:()=>`<g transform="translate(0,60)">${siren(C.red)}</g>`,
 alert4:()=>`<g transform="translate(0,100)scale(.86)">${siren(C.red)}</g>`+[C.cyan,C.green,C.gold,C.ice].map((c,i)=>gem(-165+110*i,-210+(i%3?-32:0),50,c,.5)).join(''),
 stars48:()=>star(0,0,225,C.gold,.55)+range(8).map(i=>star(...pol(292,i*Math.PI/4-Math.PI/2+Math.PI/8),34,C.white,.8)).join(''),
 streak3:()=>cal(3),streak7:()=>cal(7),
 week:()=>range(7).map(i=>{const a=i*2*Math.PI/7-Math.PI/2,g=.05,b=a+2*Math.PI/7-g*2,c=[C.cyan,C.gold,C.white,C.green,C.ice,C.red,C.violet][i],A=pol(250,a+g),B=pol(250,b+g),D=pol(120,b+g),E=pol(120,a+g);return path(`M${A}A250,250 0 0 1 ${B}L${D}A120,120 0 0 0 ${E}Z`,c,{w:9,fill:c,o:.4})}).join('')+gem(0,0,78,C.violet,.5),
 contract4:()=>page(-170,-230,340,460,C.violet)+range(4).map(i=>tick(-95,-125+i*95,26,C.gold)+wire([[-35,-125+i*95],[105,-125+i*95]],C.violet,12)).join(''),
 contract12:()=>`<g opacity=".5" transform="rotate(-12)">${page(-170,-230,340,460,C.violet)}</g>`+`<rect x="-170" y="-230" width="340" height="460" fill="#070614"/>`+page(-170,-230,340,460,C.gold)+num(12,C.gold,210,0),
 links3k:()=>path('M-255,-165H255V165H-255Z',C.gold,{w:16,fill:C.gold,o:.14})+glow(`<circle cx="-125" cy="-45" r="52" fill="${C.cyan}"/><path d="M-215,105C-210,30 -40,30 -35,105Z" fill="${C.cyan}"/>`)+[-80,-10,60].map((y,i)=>wire([[25,y],[i===2?120:200,y]],C.gold,16)).join('')+wire([[-275,205],[275,-205]],C.pink,24),
 links25k:()=>[[-195,150],[-65,150],[65,150],[195,150],[-130,10],[0,10],[130,10],[-65,-130],[65,-130]].map((p,i)=>gem(...p,92,[C.cyan,C.gold,C.pink][i%3],.25)).join('')+gem(0,-250,80,C.gold,.6),
 cores100:()=>shards(C.gold,14,150,290)+gem(0,0,165,C.gold,.2)+wire([[-60,-120],[10,-40],[-40,20],[30,130]],C.white,14),
 maxtrack:()=>chip(C.gold)+wire([[0,75],[0,-75]],C.white,22)+wire([[-58,-15],[0,-78],[58,-15]],C.white,22),
 maxall:()=>chip(C.gold)+range(5).map(i=>wire([[-88+44*i,90],[-88+44*i,90-(60+28*i)]],[C.cyan,C.green,C.pink,C.orange,C.white][i],26)).join(''),
 looks:()=>path('M-275,-90C-150,-130 -60,-105 0,-60C60,-105 150,-130 275,-90C275,60 190,140 100,120C50,108 25,60 0,30C-25,60 -50,108 -100,120C-190,140 -275,60 -275,-90Z',C.pink,{w:16,fill:C.pink,o:.35})+[-1,1].map(s=>`<path d="M${s*60},5C${s*95},-50 ${s*165},-50 ${s*205},-15C${s*165},50 ${s*95},50 ${s*60},5Z" fill="#04050c" stroke="#fff" stroke-width="8"/>`).join('')+gem(-200,190,48,C.cyan)+gem(0,205,48,C.gold,.4)+gem(200,190,48,C.green),
 score100:()=>glow(board(3,170,(x,y)=>x===1&&y===1?C.green:null))+num(100,C.green,190),
 score250:()=>glow(board(3,170,(x,y)=>x!==1&&y!==1?C.green:null))+`<rect x="-250" y="-90" width="500" height="180" fill="#04050c" fill-opacity=".8" filter="url(#soft)"/>`+num(250,C.green,205),
 score500:()=>glow(board(4,132,(x,y)=>(x+y)%2?C.gold:C.green))+`<rect x="-260" y="-105" width="520" height="210" fill="#04050c" fill-opacity=".85" filter="url(#soft)"/>`+num(500,C.gold,220),
 toolbelt:()=>`<g transform="rotate(45)">`+path('M-42,-90V230H42V-90C105,-120 110,-215 55,-262V-165H-55V-262C-110,-215 -105,-120 -42,-90Z',C.green,{w:14,fill:C.green,o:.35})+`</g>`+gem(-170,170,56,C.cyan,.3)+gem(175,165,56,C.gold,.4),
 streak25:()=>target(C.green,245)+`<circle r="150" fill="#04050c" fill-opacity=".8" filter="url(#soft)"/>`+num(25,C.green,230),
 worstenemy:()=>wire([[-300,70],[-175,-70],[-75,40]],C.pink,20)+wire([[300,-70],[185,80],[80,-30]],C.pink,20)+gem(-175,-70,62,C.cyan)+gem(185,80,62,C.cyan)+wall(0,0,125),
 flatline:()=>wire([[-400,40],[-190,40],[-140,-40],[-95,40],[-55,190],[10,-210],[70,110],[105,40],[400,40]],C.red,24),
 showoff:()=>lane(0,30)+wire(loop,C.gold,24,true)+loop.map(p=>gem(...p,74,C.gold,.4)).join(''),
 sealed:()=>path('M-150,-20H150V205H-150Z',C.ice,{w:18,fill:C.ice,o:.2})+path('M-95,-20V-95A95,95 0 0 1 95,-95V-20',C.ice,{w:26})+glow(`<circle cy="75" r="30" fill="#fff"/><path d="M0,80V145" stroke="#fff" stroke-width="22" stroke-linecap="round"/>`),
};
const FRAME={petty:c=>`<circle r="474" fill="none" stroke="${c}" stroke-width="12"/>`,
 serious:c=>`<circle r="478" fill="none" stroke="${c}" stroke-width="14"/><circle r="446" fill="none" stroke="${c}" stroke-width="5" stroke-opacity=".7"/>`+range(4).map(i=>{const a=Math.PI/4+i*Math.PI/2;return `<circle cx="${pol(462,a)[0]}" cy="${pol(462,a)[1]}" r="17" fill="#fff" stroke="${c}" stroke-width="8"/>`}).join(''),
 federal:()=>`<circle r="466" fill="none" stroke="${C.gold}" stroke-width="38" stroke-opacity=".35"/><circle r="484" fill="none" stroke="${C.gold}" stroke-width="12"/><circle r="446" fill="none" stroke="${C.gold}" stroke-width="7"/>`+range(48).map(i=>{const a=i*Math.PI/24;return `<path d="M${pol(454,a)}L${pol(476,a)}" stroke="${i%4?C.gold:'#fff'}" stroke-width="${i%4?5:12}"/>`}).join('')};
export const svg=b=>{const c=TINT[b.chapter];return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="-512 -512 1024 1024" width="100%" height="100%"><defs>
<radialGradient id="bg"><stop offset="0" stop-color="${c}" stop-opacity=".30"/><stop offset=".55" stop-color="${c}" stop-opacity=".09"/><stop offset="1" stop-color="${c}" stop-opacity=".03"/></radialGradient>
<filter id="g" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="16" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge></filter>
<filter id="G" x="-420" y="-420" width="840" height="840" filterUnits="userSpaceOnUse"><feGaussianBlur stdDeviation="22" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="b"/></feMerge></filter>
<filter id="soft" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="26"/></filter><clipPath id="in"><circle r="440"/></clipPath></defs>
<rect x="-512" y="-512" width="1024" height="1024" fill="#06070f"/><circle r="512" fill="url(#bg)"/>
<g clip-path="url(#in)"><g stroke="${c}" stroke-opacity=".17" fill="none" stroke-width="4">${[430,300,205,135].map(r=>`<rect x="${-r}" y="${-r}" width="${2*r}" height="${2*r}"/>`).join('')}<path d="M-512,-512L-90,-90M512,-512L90,-90M-512,512L-90,90M512,512L90,90"/></g>
<g transform="scale(1.3)">${ART[b.id]()}</g></g><g filter="url(#g)">${FRAME[b.severity](c)}</g></svg>`};

const missing=LIST.filter(b=>!ART[b.id]).map(b=>b.id);if(missing.length||LIST.length!==Object.keys(ART).length-1)throw Error(`art and list differ: ${missing} (${LIST.length})`);
const all=[...LIST,{id:'sealed',chapter:'sealed',severity:'petty'}],sheetOnly=process.argv.indexOf('--sheet');
const browser=await chromium.launch(),tab=await browser.newPage({viewport:{width:1024,height:1024}});
const shoot=async(b,size,file)=>{await tab.setViewportSize({width:size,height:size});await tab.setContent(`<body style="margin:0;background:#06070f">${svg(b)}`);mkdirSync(dirname(file),{recursive:true});await tab.screenshot({path:file,type:'jpeg',quality:size>500?92:86})};
if(sheetOnly<0)for(const b of all){
 if(b.id!=='sealed')await shoot(b,1024,join(root,`docs/gamecenter/achievements/${b.id}.jpg`));
 const set=join(root,`App/GRID_BREAKER/Assets.xcassets/Charges/charge-${b.id}.imageset`);await shoot(b,384,join(set,'art.jpg'));
 writeFileSync(join(set,'Contents.json'),JSON.stringify({images:[{filename:'art.jpg',idiom:'universal'}],info:{author:'xcode',version:1}},null,2)+'\n')}
if(sheetOnly<0)writeFileSync(join(root,'App/GRID_BREAKER/Assets.xcassets/Charges/Contents.json'),JSON.stringify({info:{author:'xcode',version:1}},null,2)+'\n');
await tab.setViewportSize({width:1500,height:100});
await tab.setContent(`<body style="margin:20px;background:#06070f;display:grid;grid-template-columns:repeat(8,1fr);gap:14px;font:700 13px monospace;color:#fff;text-align:center">${all.map(b=>`<div><img width="168" height="168" style="border-radius:50%" src="data:image/svg+xml,${encodeURIComponent(svg(b))}"><br>${b.title??'Sealed'}</div>`).join('')}`);
await tab.waitForTimeout(500);await tab.screenshot({path:sheetOnly<0?join(root,'docs/gamecenter/achievements/_preview.jpg'):process.argv[sheetOnly+1],type:'jpeg',quality:88,fullPage:true});await browser.close();

// The list for App Store Connect. The first thirteen are live since v1.3: their id and points can never change.
if(sheetOnly<0){
 const LIVE={firstfever:10,feverloop:25,streak25:50,failsafe:10,toolbelt:10,grid4x4:25,score100:10,score250:25,score500:50,core1:25,core5:75,core10:100,maxtrack:100};
 const PAST={Break:'Broke',Reach:'Reached',Make:'Made',Start:'Started',Close:'Closed',Let:'Let',Set:'Set',Get:'Got',Burn:'Burned',Finish:'Finished',Beat:'Beat',Earn:'Earned',Play:'Played',Link:'Linked',Change:'Changed',Score:'Scored',Grab:'Grabbed'};
 const clue=id=>swift.match(new RegExp(`id: "${id}"[\\s\\S]*?clue: "([^"]+)"`))?.[1];
 const rows=LIST.map(b=>{const verb=b.text.split(' ')[0],hidden=b.chapter==='sealed';if(!PAST[verb])throw Error('no past tense for '+verb);
  return{id:`nl.gridbreaker.ach.${b.id}`,referenceName:b.title,status:b.id in LIVE?'live since 1.3':'new in 2.0',points:LIVE[b.id]??10,hidden,repeatable:false,title:b.title,
   descriptionBefore:hidden?clue(b.id):b.text,descriptionAfter:b.text.replace(verb,PAST[verb]),image:`docs/gamecenter/achievements/${b.id}.jpg`}});
 mkdirSync(join(root,'docs/release/2.0'),{recursive:true});
 writeFileSync(join(root,'docs/release/2.0/achievements.json'),JSON.stringify({locale:'en-US',note:'Points of live achievements were read from App Store Connect on 2026-12-23. Keep the total at 1000 or less.',total:rows.reduce((a,r)=>a+r.points,0),achievements:rows},null,1)+'\n')}
