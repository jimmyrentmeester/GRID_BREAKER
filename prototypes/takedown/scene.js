// Everything you see on the board. Effects only start from engine events; the scene never decides.
import {calm,view,c2,put,begin,render,PAL,mix,resize as fit} from './gfx.js';
import {snd} from './audio.js';

const FONT='ui-monospace,"SF Mono",Menlo,"Roboto Mono",monospace',$=id=>document.getElementById(id);
export const ICE=[.36,.72,1],HEART=[1,.16,.34];
export const TINT={halcyon:ICE,helix:PAL.worm,aurum:[1,.70,.18],kryos:[.62,.86,1]};
const GOLD=TINT.aurum,FROST=TINT.kryos,EMBER=[1,.52,.16];
/** What the scene draws. `props` are 3D objects that sit on top of menu elements. */
export const S={G:null,corp:'halcyon',finger:null,props:[],over:false,onDone:null,hint:false};
export const L={};

const probe=document.createElement('div');probe.style.cssText='position:fixed;visibility:hidden;padding-top:env(safe-area-inset-top);padding-bottom:env(safe-area-inset-bottom)';document.body.append(probe);
const SAFE={t:parseFloat(getComputedStyle(probe).paddingTop)||0,b:parseFloat(getComputedStyle(probe).paddingBottom)||0};
export function layout(){const{W,H}=view,n=S.G?S.G.cols:4;L.top=Math.max(14,SAFE.t+8);L.S=Math.min(W-24,H*.485,560);L.bx=(W-L.S)/2;L.by=H-L.S-Math.max(18,SAFE.b+10);L.cell=L.S/n;L.cx=W/2;
 const a=L.top+56,b=L.by-52;L.cy=(a+b)/2;L.R=Math.min(118,(b-a-24)/3,W*.32);
 $('ram').style.cssText=`left:${L.bx+4}px;width:${L.S-8}px;top:${L.by-34}px`;$('hud').style.paddingTop=L.top+'px'}
export function resize(){fit();layout()}
export const cellXY=i=>{const n=S.G.cols;return[L.bx+(i%n+.5)*L.cell,L.by+(Math.floor(i/n)+.5)*L.cell]};
const gridXY=(x,y)=>[L.bx+x*L.cell,L.by+y*L.cell];

// ---------- effect state ----------
let T=0,camZ=0,warp=0,warpGo=0,flash=0,flashC=[1,1,1],ca=0,shake=0,feverV=0,danger=0,recoil=0,recoilV=0,stop=0;
let coreShow=1,coreHit=0,coreIn=0,shardT=9,fuse=null,lid=1,expose=0,dim=0,sinceP=9,look=[0,0],stareT=0,wantPop=0,frost=0,frozen=0,heat=0,vault=0,wheel=0,wheelTo=0;
const rings=[],parts=[],ghosts=[],bolts=[],waves=[],texts=[],later=[],seen=new Map(),pulse={};
export const after=(s,f)=>later.push({t:s,f});
const ring=(x,y,c,r=40,l=.32)=>{rings.push({x,y,c,r,l,t:0});if(rings.length>24)rings.shift()};
const wave=(x,y,s,sp=620,l=.6)=>{waves.push({x,y,s,sp,l,t:0});if(waves.length>4)waves.shift()};
export const text=(x,y,s,c,z,l=.9,vy=-60)=>texts.push({x,y,s,c,z,l,vy,t:0});
export function burst(x,y,c,n,sp,sz=1){if(calm)n=Math.ceil(n*.3);for(let i=0;i<n;i++){const a=Math.random()*6.283,s=sp*(.25+Math.random()*.9);parts.push({x,y,vx:Math.cos(a)*s,vy:Math.sin(a)*s,t:0,l:.28+Math.random()*.5,c:Math.random()<.25?[1,1,1]:c,z:sz*(.6+Math.random()*.8)})}if(parts.length>520)parts.splice(0,parts.length-520)}
/** A defence shard on the corp screen going dark. */
export function shatterAt(x,y){burst(x,y,PAL.red,46,520,1.5);burst(x,y,[1,1,1],14,300);wave(x,y,1.5,760,.8);flash=.25;flashC=PAL.red;ca=1.4;shake=calm?0:9;snd.cut();snd.click()}

export function enter(){for(const a of[rings,parts,ghosts,bolts,waves,texts,later])a.length=0;seen.clear();for(const k in pulse)delete pulse[k];fuse=null;coreShow=1;coreIn=-.2;shardT=9;warpGo=.95;stop=0;lid=1;expose=0;frost=frozen=heat=vault=0;sinceP=9;S.over=false;layout()}
export const dive=()=>{warpGo=.8};

const KC={daemon:PAL.a,armored:PAL.b,cache:PAL.c,worm:PAL.worm,firewall:PAL.red,key:GOLD,bar:GOLD,ice:FROST,src:[.9,.96,1],dst:PAL.c,seg:PAL.worm},KS={daemon:0,armored:1,cache:2,firewall:3,worm:4,src:2,seg:0,key:5,bar:6,ice:7};
const rgb=c=>`rgb(${c.map(v=>Math.round(Math.min(1,v)*255))})`;
const big=(s,c,z=30)=>text(L.cx,L.by-84,s,c,z,1.15,-14);
const RAGE={halcyon:['NOW IT IS ANGRY','IT SEES EVERYTHING'],aurum:['A LONGER CODE','EVERY LAST KEY'],kryos:['IT FIGHTS BACK','ABSOLUTE ZERO']};
const LABEL={sweep:'TRACED',light:'SPOTTED',bite:'BITTEN',overrun:'OVERRUN',wall:'CUT',cold:'YOU MOVED'};

export function juice(ev){const g0=S.G;for(const e of ev){const p=e.cell!=null&&e.cell>=0?cellXY(e.cell):null;switch(e.t){
 case'link':{const c=KC[e.kind];pulse[e.cell]=1;burst(...p,c,7,170,.7);ring(...p,c,L.cell*.62+e.n*3);snd.link(e.n);if(e.n>=3)ca=Math.max(ca,.12*Math.min(6,e.n));
  if(S.G.rule.want&&e.n===S.G.rule.want){ring(...p,PAL.c,L.cell*1.1,.45);snd.star(0)}break}
 case'crack':burst(...p,PAL.b,16,260);snd.crack();shake=Math.max(shake,3);break;
 case'ghost':burst(...p,[.8,.9,1],26,320);wave(...p,.7);text(p[0],p[1]-20,'GHOSTED',[.85,.95,1],17);snd.crack();break;
 case'corrupt':burst(...p,PAL.red,9,150,.8);snd.corrupt();break;
 // AURUM
 case'show':pulse[e.cell]=1.4;ring(...p,GOLD,L.cell*.8,.4);snd.note(e.i);break;
 case'wrong':if(p){burst(...p,PAL.red,16,280);text(p[0],p[1]-24,'WRONG KEY',PAL.red,20);shake=Math.max(shake,calm?0:6)}snd.jam();break;
 case'vault':after(.4,()=>{flash=.35;flashC=GOLD;wave(L.cx,L.cy,1.9,900,.9);burst(L.cx,L.cy,GOLD,70,640,1.5);shake=calm?0:12;big('VAULT OPEN',GOLD,30);snd.vault()});break;
 case'shut':shake=Math.max(shake,calm?0:8);ring(L.cx,L.cy,GOLD,L.R*1.6,.5);big('LOCKED AGAIN',[1,.8,.6],20);snd.clank();snd.jam();break;
 case'fade':burst(...p,[.6,.5,.3],8,120,.8);text(p[0],p[1],'GONE',[1,.62,.5],15,.7,-24);break;
 // KRYOS
 case'freeze':ring(...p,FROST,L.cell*.7);snd.frost();break;
 case'chip':burst(...p,FROST,12,240);snd.crack();break;
 case'melt':burst(...p,FROST,26,380,1.2);burst(...p,EMBER,8,200);wave(...p,.5,460,.4);snd.melt();break;
 case'drift':snd.slide();break;
 case'chill':snd.chill();if(!g0.isBoss||g0.holding)text(L.cx,L.by-84,'FREEZING',FROST,22,.9,-6);break;
 case'snap':frozen=1;flash=.22;flashC=FROST;wave(L.cx,L.by+L.S/2,1.1,900,.7);big('HOLD STILL',[1,1,1],30);snd.snap();break;
 case'release':if(e.held){big('NOW LET GO \u00d7'+g0.rule.cold.mult,PAL.c,28);wave(L.cx,L.by+L.S/2,.9);snd.star(1)}burst(L.cx,L.by+L.S/2,FROST,30,520,1.1);snd.melt();break;
 case'burn':after(.45,()=>{burst(L.cx,L.cy,EMBER,10+e.heat*8,300+e.heat*70,1.2);ring(L.cx,L.cy,EMBER,L.R*(1+.15*e.heat),.5);snd.ember(e.heat)});break;
 case'cool':ring(L.cx,L.cy,FROST,L.R*1.3,.6);snd.frost();break;
 case'stasis':stop=calm?.05:.35;flash=.3;flashC=FROST;wave(L.cx,L.by+L.S/2,1.8);big('STASIS',FROST,40);snd.snap();break;
 case'hop':case'slither':if(e.t==='slither')snd.slither();break;
 case'clank':ring(...p,[.7,.8,.8],L.cell*.6);burst(...p,[.7,.9,.8],6,160,.7);snd.clank();break;
 case'hatch':burst(...p,PAL.worm,16,240);ring(...p,PAL.worm,L.cell);snd.hiss();break;
 case'sweepWarn':snd.warn();break;
 case'sweepFire':snd.sweep();shake=Math.max(shake,5);break;
 case'ping':sinceP=0;wave(L.cx,L.by+L.S/2,.5,520,.9);snd.ping();break;
 case'drop':ring(...p,[1,1,1],L.cell);text(p[0],p[1]-20,'PACKET LOST',[1,.6,.65],17);snd.jam();break;
 case'click':after(.35,()=>{coreHit=1;wantPop=1;ca=.7;ring(L.cx,L.cy,PAL.c,L.R*1.5,.5);burst(L.cx,L.cy,PAL.c,22,360);snd.click()});break;
 case'jam':after(.2,()=>{shake=Math.max(shake,calm?0:5);snd.jam()});break;
 case'deliver':snd.deliver(e.n);break;
 case'blink':snd.blink();big('IT BLINKED',ICE,28);break;
 case'open':snd.blink();break;
 case'shieldDown':after(.35,()=>{big('SHIELD DOWN',PAL.c);burst(L.cx,L.cy,[.8,.92,1],50,560,1.4);wave(L.cx,L.cy,1.2);snd.crack();snd.click()});break;
 case'shieldUp':ring(L.cx,L.cy,[.8,.92,1],L.R*1.9,.6);snd.jam();break;
 case'stage':after(.5,()=>{flash=.35;flashC=PAL.red;shake=calm?0:16;ca=1.6;wave(L.cx,L.cy,1.8,900,.9);snd.boss();text(L.cx,L.by-84,RAGE[S.corp]?.[e.stage-1]??'IT IS ANGRY',PAL.red,24,1.5,-10)});break;
 case'expose':after(.45,()=>{flash=.3;flashC=HEART;wave(L.cx,L.cy,2,900,.9);shake=calm?0:14;snd.boss();big('HEART EXPOSED',HEART,28)});break;
 case'rise':snd.hiss();big('IT GROWS BACK',PAL.worm,24);break;
 case'heal':ring(L.cx,L.cy,PAL.worm,L.R*1.8,.6);big('FED BY ITS BROOD',PAL.worm,20);snd.hiss();break;
 case'overrun':for(const c of e.cells)burst(...cellXY(c),PAL.red,16,420,1.2);flash=.4;flashC=PAL.red;shake=calm?0:18;ca=2;stop=.1;text(L.cx,L.by+L.S/2,'OVERRUN',PAL.red,40,1.1);text(L.cx,L.by+L.S/2+38,'\u22126 s RAM',[1,.7,.7],20,1.1);snd.cut();break;
 case'cut':cut(e,p);break;
 case'detonate':detonate(e);break;
 case'fever':flash=.5;flashC=PAL.c;wave(L.cx,L.by+L.S/2,1.6,900,.9);big('FEVER',PAL.c,46);snd.fever();break;
 case'reboot':flash=.7;flashC=[1,1,1];wave(L.cx,view.H/2,2,900,1);big('REBOOTED',[1,1,1],34);snd.fever();break;
 case'won':after(.1,()=>S.onDone?.(true));break;
 case'over':flash=.6;flashC=PAL.red;shake=20;ca=2.5;snd.over();after(1,()=>{S.over=true;S.onDone?.(false)});break}}}

function cut(e,p){const pts=e.cells.map(cellXY);if(S.finger&&pts.length)pts.push([S.finger.x,S.finger.y]);
 for(let i=1;i<pts.length;i++)for(let j=0;j<9;j++){const k=Math.random(),a=pts[i-1],b=pts[i];parts.push({x:a[0]+(b[0]-a[0])*k,y:a[1]+(b[1]-a[1])*k,vx:(Math.random()-.5)*190,vy:-60-Math.random()*150,g:900,t:0,l:.5+Math.random()*.4,c:Math.random()<.4?[1,1,1]:PAL.red,z:1.5})}
 for(const q of pts)burst(...q,PAL.red,10,260);const at=p??(S.finger?[S.finger.x,S.finger.y]:[L.cx,L.by+L.S/2]);burst(...at,PAL.red,34,480,1.3);wave(...at,1.3);
 flash=.32;flashC=PAL.red;ca=1.5;shake=calm?0:14;stop=.09;text(at[0],at[1]-30,LABEL[e.why]??'CUT',PAL.red,30,.9);snd.cut()}

const PRE=.075; // the breath before the bang: the line tightens, then it goes
function detonate(e){const step=e.n>7?.042:.055,all=[...e.cells,...e.arcs],hits=e.good&&e.gain>0,share=e.gain/all.length;
 all.forEach((c,i)=>{const q=cellXY(c),k=i<e.kinds.length?e.kinds[i]:'daemon',col=!e.good?mix(KC[k],[.35,.4,.5],.6):feverV>.5?PAL.c:KC[k];ghosts.push({x:q[0],y:q[1],k,id:c,t:0,l:PRE+i*step,col});
  after(PRE+i*step,()=>{pulse[c]=1.6;recoilV+=60+e.n*12;ring(...q,col,L.cell*(.8+Math.min(.8,i*.1)),.36);burst(...q,col,10+Math.min(14,e.n*2),260+e.n*26,1);wave(...q,.25+.07*Math.min(8,i),430,.35);snd.pop(i,e.n);shake=Math.max(shake,calm?0:1.5+i*.8);
   if(hits)bolts.push({x:q[0],y:q[1],t:0,l:.30,c:col,d:share,bend:(q[0]-L.cx)*.9+(Math.random()-.5)*90,z:1+Math.min(1.2,e.n*.12)})})});
 for(const c of e.burned){const q=cellXY(c);ghosts.push({x:q[0],y:q[1],k:'firewall',id:c,t:0,l:PRE,col:PAL.red});after(PRE,()=>burst(...q,PAL.red,22,360))}
 const q=cellXY(e.cells[e.cells.length-1]),end=PRE+all.length*step,damage=S.G.job.unit==='damage';fuse={pts:e.cells.map(cellXY),t:0,step,loop:e.circuit};
 if(e.clutch){stop=.16;big('CLUTCH \u00d71.5',PAL.c);snd.clutch()}
 after(end*.6,()=>{if(damage&&e.gain>0)text(q[0],q[1]-26,'+'+e.gain,e.n>=5||e.circuit?PAL.c:[.9,1,1],18+Math.min(26,e.n*3.2),.8);
  if(e.note)text(damage&&e.gain>0?L.cx:q[0],damage&&e.gain>0?L.by-84:q[1]-26,e.note,e.good?PAL.c:[1,.62,.68],e.good?25:19,1,damage&&e.gain>0?-12:-50);
  if(e.good&&(e.n>=5||e.circuit)){flash=.05+.015*e.n;flashC=e.circuit?PAL.c:PAL.a;ca=Math.max(ca,.8);wave(...q,.6+.08*e.n,760,.7)}});
 if(S.G.phase==='breach')after(end+.32,kill)}
function kill(){const boss=S.G.isBoss,c=TINT[S.corp];coreShow=0;coreIn=-99;shardT=0;flash=boss?.9:.5;flashC=[1,1,1];ca=3;shake=calm?0:boss?34:24;stop=calm?0:boss?.75:.30;wave(L.cx,L.cy,2.6,1000,1.1);warpGo=1;
 for(const k of[c,PAL.b,PAL.c])burst(L.cx,L.cy,k,boss?90:54,820,1.9);text(L.cx,L.cy,boss?S.G.job.name+' IS DOWN':'JOB DONE',[1,1,1],boss?34:30,1.4,-10);snd.breach();if(boss)snd.boss()}

// ---------- 3D objects ----------
/** One boss, as it floats in menus and above the board. */
export function drawBoss(id,x,y,r,o={}){const{hit=0,dmg=0,open=1,gaze=null,ex=0,a=1}=o,c=TINT[id];
 if(id==='halcyon'){const g=gaze??[Math.sin(T*.7)*.5,Math.sin(T*.43)*.35];put(x,y,r*1.52,r*1.52,0,9,dmg,mix(c,PAL.red,dmg*.45),a,...g,open,hit)}
 else if(id==='helix')put(x,y,r*1.72,r*1.72,0,12,1,c,a,ex,hit,dmg,2.2+ex*3);
 else if(id==='aurum')put(x,y,r*1.42,r*1.42,0,13,1,c,a,o.vault??0,hit,dmg,o.wheel??T*.25)
 else put(x,y,r*1.62,r*1.62,0,14,1,c,a,o.heat??.12+.1*Math.sin(T*.8),hit,dmg)}
const node=(x,y,r,shape,c,{a=1,life=-1,linked=0,pop=1,seed=0}={})=>put(x,y,r,r,0,1,seed,c,a,shape,life,linked,Math.max(.01,pop));
const wire=(a,b,c,al,w=1.6,j=.6,i=0)=>{const dx=b[0]-a[0],dy=b[1]-a[1],l=Math.hypot(dx,dy);if(l>2)put((a[0]+b[0])/2,(a[1]+b[1])/2,l/2+3,22,Math.atan2(dy,dx),5,i,c,al,w,j)};

function drawProps(){for(const p of S.props){const r=p.el.getBoundingClientRect();if(!r.width||r.bottom<-80||r.top>view.H+80)continue;const x=r.left+r.width/2,y=r.top+r.height/2,s=Math.min(r.width,r.height)/2;
 if(p.boss){for(let i=0;i<(p.guards?.length??0);i++){const g=p.guards[i];if(!g.up)continue;const an=T*.35+i*2.094,gx=x+Math.cos(an)*s*1.75,gy=y+Math.sin(an)*s*.62,front=Math.sin(an);g.x=gx;g.y=gy;g.front=front;if(front<0){wire([x,y],[gx,gy],PAL.red,.35,1.1,.3,i);node(gx,gy,s*.30,3,PAL.red,{seed:i})}}
  drawBoss(p.boss,x,y,s,p.o);
  for(const g of p.guards??[])if(g.up&&g.front>=0){wire([x+(g.x-x)*.45,y+(g.y-y)*.45],[g.x,g.y],PAL.red,.45,1.1,.3,1);node(g.x,g.y,s*.36,3,PAL.red)}}
 else if(p.shape!=null)node(x,y,s,p.shape,p.c,{a:p.a??1,seed:p.seed??0})}}

// ---------- the board ----------
const show=(i,now)=>{ // how visible a cell is when the lights are off
 const g=S.G;if(!g.rule.dark)return 1;let v=Math.exp(-sinceP*1.5);const[x,y]=cellXY(i);if(S.finger&&g.holding)v=Math.max(v,1.25-Math.hypot(S.finger.x-x,S.finger.y-y)/(L.cell*1.55));
 for(const id of g.chain){const[a,b]=cellXY(g.node(id).cell);v=Math.max(v,1.05-Math.hypot(a-x,b-y)/(L.cell*1.3))}return Math.max(now,Math.min(1,v))};

function drawCore(g,dt){const boss=g.isBoss,R0=g.rule,c=TINT[S.corp];
 coreIn=Math.min(1,coreIn+dt*1.6);if(coreIn<=0)return;const e=1-Math.pow(1-coreIn,3),R=L.R*e*(1+coreHit*.07),want=g.core/g.coreMax;coreShow=Math.max(want,coreShow);
 const x=L.cx+(Math.random()-.5)*coreHit*7,y=L.cy+(Math.random()-.5)*coreHit*7,dmg=1-coreShow;
 lid+=((R0.shut>0?0:1)-lid)*Math.min(1,dt*14);expose+=((R0.open>0?1:0)-expose)*Math.min(1,dt*6);
 vault+=((S.corp==='aurum'&&boss&&R0.open>0?1:0)-vault)*Math.min(1,dt*7);wheelTo=R0.lock?.ids.length?R0.lock.next*1.05+R0.lock.lit*.25:wheelTo;wheel+=(wheelTo-wheel)*Math.min(1,dt*10);heat+=((R0.heat??0)/4-heat)*Math.min(1,dt*5);
 const f=S.finger,to=f&&g.holding?[(f.x-L.cx)/view.W*1.7,Math.min(1,(f.y-L.cy)/view.H*1.6)]:R0.eye?[(gridXY(R0.eye.x,0)[0]-L.cx)/view.W*1.5,.45]:[Math.sin(T*.7)*.4,.3];look=look.map((v,i)=>v+(to[i]-v)*Math.min(1,dt*9));
 if(boss)drawBoss(S.corp,x,y,R*1.02,{hit:coreHit,dmg,open:lid,gaze:look,ex:expose,vault,wheel,heat});
 else put(x,y,R*1.4,R*1.4,0,6,1,mix(c,PAL.a,.25),e,(g.job.id-1)%4,dmg,coreHit,0);
 if(R0.shield?.on){for(let i=0;i<3;i++)put(L.cx,L.cy,R*(1.24+.09*i),R*(1.24+.09*i),0,4,0,[.75,.9,1],.24+.12*Math.sin(T*3+i*2),.93,.022)}
 let pv=0;if(g.chain.length&&g.job.unit==='damage'&&!R0.want&&!(R0.snakes&&!R0.open)){let s=0;for(const id of g.chain)s+=g.c.pts[g.node(id).kind];pv=s*g.mult*(g.fever>0?2:1)*(R0.shut>0||S.corp==='helix'&&R0.open>0?2:1)/g.coreMax;
  if(R0.power)pv*=R0.power*Math.max(.4,1-.1*(R0.ice?.count??0));if(R0.cold)pv*=R0.cold.mult;if(boss&&R0.lock&&!(R0.open>0))pv=0;if(g.job.rule==='tripwire')pv*=g.sweeps.some(s=>!s.fired&&s.t>=g.c.sweepWarn-g.c.clutchWindow&&g.chain.some(id=>g.onLine(g.node(id).cell,s)))?2.4:.2}
 put(L.cx,L.cy,L.R*1.5+8,L.R*1.5+8,0,8,0,boss?mix(c,PAL.red,dmg):c,1,coreShow,Math.min(pv,coreShow))}

function drawBoard(g,dt){const n=g.cols,cs=L.cell,R0=g.rule,A=mix(PAL.a,PAL.c,feverV);sinceP+=dt;
 for(let i=0;i<n*n;i++){const[x,y]=cellXY(i),m=g.at(i);pulse[i]=(pulse[i]||0)*Math.exp(-dt*6);const v=show(i,.10),hot=m&&m.kind==='firewall';
  const col=hot?PAL.red:m?mix(KC[m.kind],PAL.c,m.fixed?0:feverV):mix(mix(PAL.dim,TINT[S.corp],.25),PAL.c,feverV*.6);put(x,y,cs*.5-2,cs*.5-2,0,0,i,col,v,m&&m.kind!=='dst'?1:0,m?.linked?1:0,pulse[i])}
 for(const l of R0.lights?.list??[]){if(!l.on)continue;const[x,y]=gridXY(l.x,l.y),r=l.r*cs*1.12;put(x,y,r,r,0,10,0,l.chase?mix(ICE,[1,1,1],.35):[1,.95,.78],1,R0.lights.seen);
  if(l.chase)put((x+L.cx)/2,(y+L.cy)/2,Math.hypot(x-L.cx,y-L.cy)/2,cs*.55,Math.atan2(y-L.cy,x-L.cx),2,0,ICE,.22+.3*R0.lights.seen)}
 for(const s of g.sweeps){const w=Math.min(1,s.t/g.c.sweepWarn),f=s.fired?1:0,z=Math.max(0,1-(s.t-g.c.sweepWarn)/g.c.sweepLive);
  if(s.axis===0)put(L.cx,L.by+(s.index+.5)*cs,L.S/2,cs*.5,0,7,0,PAL.red,1,w,f,z);else put(L.bx+(s.index+.5)*cs,L.by+L.S/2,L.S/2,cs*.5,Math.PI/2,7,0,PAL.red,1,w,f,z)}
 // the floor slides: arrows run the way each row goes, and a held row lights up instead
 if(R0.floor){const held=new Set(g.chain.map(id=>Math.floor(g.node(id).cell/n))),k=R0.floor.t/R0.floor.every;for(let r=0;r<n;r++){const y=L.by+(r+.5)*cs,w=R0.floor.way(r);if(held.has(r)){put(L.cx,y,L.S/2,cs*.5,0,2,0,PAL.a,.35);continue}
   for(let i=0;i<3;i++){const f=((i/3+T*.16)%1),x=L.bx+(w>0?f:1-f)*L.S,a=Math.sin(f*3.14159)*(.35+.9*k*k);for(const q of[-1,1])put(x-w*cs*.07,y+q*cs*.07,cs*.12,2.6,q*w*-.8,3,0,FROST,a)}}}
 // the order of the keys, as long as the lock shows it
 const K=R0.lock;if(K?.ids.length&&K.shown)for(let i=1;i<K.lit;i++)wire(cellXY(g.node(K.ids[i-1]).cell),cellXY(g.node(K.ids[i]).cell),GOLD,.55,1.8,.2,i);
 // cold creeps in from the edges before it snaps
 const Cd=R0.cold;frozen=Cd?.state==='frozen'?1:frozen*Math.exp(-dt*7);const creep=Cd?Cd.state==='warn'?Cd.t:Cd.state==='frozen'?1.15:0:0;frost+=(creep-frost)*Math.min(1,dt*(creep>frost?9:5));if(frost>.02)put(L.cx,L.by+L.S/2,L.S/2,L.S/2,0,15,0,FROST,1,frost,frozen);
 // bodies: a cord from tail to head
 const at=m=>{const s=seen.get(m.id);return s?[s.x,s.y]:cellXY(m.cell)};
 for(const s of R0.snakes?.list??[]){const ids=[...s.ids,...(s.head?[s.head]:[])].map(id=>g.node(id)).filter(Boolean);for(let i=1;i<ids.length;i++)wire(at(ids[i-1]),at(ids[i]),i===ids.length-1&&s.head?PAL.red:PAL.worm,.75*show(ids[i].cell,.12),3.2,.25,i)}
 // spores hang together
 if(g.job.rule==='infection'){const w=g.nodes.filter(m=>m.kind==='firewall');for(const a of w)for(const b of w)if(a.id<b.id&&g.adjacent(a.cell).includes(b.cell))wire(cellXY(a.cell),cellXY(b.cell),PAL.red,.4,1.6,.5,a.cell)}
 // live wire
 const heat=Math.min(1,g.chain.length/8),want=R0.want||0,exact=want&&g.chain.length===want,late=want&&g.chain.length>want;
 const clutch=g.chain.length&&g.sweeps.some(s=>!s.fired&&s.t>=g.c.sweepWarn-g.c.clutchWindow&&g.chain.some(id=>g.onLine(g.node(id).cell,s)));
 if(g.chain.length){const pts=g.chain.map(id=>at(g.node(id)));let wc=clutch||exact?mix(PAL.c,[1,1,1],.5+.5*Math.sin(T*(exact?22:60))):late?mix(PAL.red,[1,1,1],.2):mix(mix(PAL.a,[1,1,1],.15),PAL.c,want?0:Math.max(heat*.8,feverV));
  if(g.slowed())wc=mix(wc,ICE,.6);if(S.finger&&g.holding)pts.push([S.finger.x,S.finger.y]);
  for(let i=1;i<pts.length;i++)wire(pts[i-1],pts[i],wc,i===pts.length-1&&g.holding?.6:1,1.6+heat*1.6,.6+heat,i);
  if(S.finger)put(S.finger.x,S.finger.y,70+heat*50,70+heat*50,0,2,0,wc,.45+heat*.35);
  if(g.chain.length>=g.circuitMin()&&!R0.carrying?.()){const q=pts[0];put(q[0],q[1],cs*.62,cs*.62,0,4,0,PAL.c,.6+.4*Math.sin(T*12),.80+.08*Math.sin(T*8),.05)}}
 // pieces
 const carry=R0.carrying?.();
 for(const m of g.nodes){let s=seen.get(m.id);const[x,y]=cellXY(m.cell);if(!s){s={x,y,b:0,k:m.kind};seen.set(m.id,s)}if(s.k!==m.kind){s.k=m.kind;s.b=.4}if(R0.floor&&Math.abs(x-s.x)>L.S*.5)s.x=x<s.x?L.bx-cs*.5:L.bx+L.S+cs*.5;let gx=x,gy=y,near=0;
  if(S.finger&&g.holding&&m.kind!=='firewall'&&!m.fixed&&frozen<.5){const dx=S.finger.x-x,dy=S.finger.y-y,d=Math.hypot(dx,dy),R=cs*1.75;if(d<R){near=(1-d/R)**2;const pull=(m.linked?.10:.24)*(calm?0:1);gx+=dx*pull*near;gy+=dy*pull*near}}
  s.b=Math.min(1,s.b+dt*5.5);const e=s.b<1?1+2.2*Math.pow(s.b-1,3)+1.2*Math.pow(s.b-1,2):1,f=1-Math.exp(-dt*(m.fixed?13:22));s.x+=(gx-s.x)*f;s.y+=(gy-s.y)*f;s.live=T;
  const v=show(m.cell,m.linked?1:.05);
  if(m.kind==='dst'){put(s.x,s.y,cs*.5,cs*.5,0,11,0,PAL.c,1,1,carry?1:.25);continue}
  if(m.kind==='src'){put(s.x,s.y,cs*.54,cs*.54,0,11,0,[.8,.92,1],1,-1,carry?.3:.9);node(s.x,s.y,cs*.42,2,[.85,.95,1],{linked:m.linked?1:0,pop:e});continue}
  if(m.kind==='key'){const i=K?.ids.indexOf(m.id)??-1,lit=m.linked||i>=0&&i<K.lit&&K.shown?1:0;node(s.x,s.y,cs*(.60+.05*lit),5,GOLD,{life:lit,linked:m.linked?1:0,pop:e});continue}
  if(m.kind==='bar'){const v=m.v/R0.top,late=m.t>R0.top*.55?.55+.45*Math.sin(T*24):1;node(s.x,s.y,cs*(.36+.30*v),6,mix(mix(GOLD,[.75,.5,.3],.6*(1-v)),[1,1,.85],v*.25),{seed:m.id*1.7,linked:m.linked?1:0,pop:e,a:late});continue}
  if(m.kind==='ice'){node(s.x,s.y,cs*.70,7,FROST,{seed:m.id*1.7%9,life:m.hp>1?1:0,pop:e});continue}
  if(m.kind==='seg'){const S1=R0.snakes.of(m.id),tail=S1&&R0.snakes.tail(S1)===m.id,main=S1?.head;const c=m.linked?mix(PAL.worm,[1,1,1],.4):tail?mix(PAL.worm,[1,1,.7],.45):mix(PAL.worm,[.1,.5,.3],.35);
   node(s.x,s.y,cs*(tail?.56:main?.52:.46),0,c,{a:v,seed:m.id*1.7,linked:m.linked?1:0,pop:e});if(tail)put(s.x,s.y,cs*.6,cs*.6,0,4,0,mix(PAL.worm,[1,1,.6],.5),v*(.75+.35*Math.sin(T*7)),.78+.06*Math.sin(T*7),.045);continue}
  const shp=m.kind==='armored'&&!m.shell?0:KS[m.kind],lit=R0.lit?.(m.cell)&&m.kind!=='firewall',col=m.kind==='firewall'?PAL.red:mix(KC[m.kind],PAL.c,Math.max(feverV,lit?.75:0)),z=cs*(m.head?.70:.56+.07*near);
  node(s.x,s.y,z,shp,near?mix(col,[1,1,1],near*.25):col,{a:v,life:m.life>1e6?-1:Math.max(0,m.life/m.max),linked:m.linked?1:0,pop:e,seed:m.id*1.7})}
 for(const[k,s]of seen)if(s.live!==T)seen.delete(k);
 // the longer a light rests on you, the louder it gets
 const st=R0.lights?.seen??0;if(st>.05){stareT-=dt;danger=Math.max(danger,st);if(stareT<=0){stareT=.14-.08*st;snd.stare(st)}}}

function drawFx(g,dt,A){
 if(fuse){fuse.t+=dt;const P=fuse.pts,n=P.length+(fuse.loop?1:0);let live=false;for(let i=1;i<n;i++){if(fuse.t>PRE+i*fuse.step)continue;live=true;const k=Math.min(1,fuse.t/PRE);wire(P[i-1],P[i%P.length],mix(PAL.c,[1,1,1],k),1+k*.6,2+k*3,1.8*(1-k),i)}if(!live)fuse=null}
 for(let i=rings.length-1;i>=0;i--){const r=rings[i];r.t+=dt/r.l;if(r.t>=1){rings.splice(i,1);continue}const k=1-Math.pow(1-r.t,3);put(r.x,r.y,r.r*(.35+.65*k)*1.1,r.r*(.35+.65*k)*1.1,0,4,0,r.c,(1-r.t)*(1-r.t)*1.3,.9,.03+.05*(1-r.t))}
 for(let i=ghosts.length-1;i>=0;i--){const m=ghosts[i];m.t+=dt;if(m.t>m.l+.10){ghosts.splice(i,1);continue}const k=Math.max(0,(m.t-m.l)/.10);if(k>0)put(m.x,m.y,L.cell*(.5+k*.5),L.cell*(.5+k*.5),0,2,0,[1,1,1],1.8*(1-k));const w=Math.min(1,m.t/PRE);if(k<.6)node(m.x,m.y,L.cell*.56,KS[m.k]??0,mix(m.col,[1,1,1],.35*w),{life:1,linked:1,pop:1-.22*w+k,seed:m.id*2.3})}
 for(let i=bolts.length-1;i>=0;i--){const b=bolts[i];b.t+=dt/b.l;const pos=t=>{const u=t*t*(1.6-.6*t);return[b.x+(L.cx-b.x)*u+b.bend*Math.sin(u*3.1416)*.6,b.y+(L.cy-b.y)*u]};
  if(b.t>=1){bolts.splice(i,1);if(coreIn>0&&g){coreHit=Math.min(1,coreHit+.3);coreShow-=b.d/g.coreMax;burst(L.cx+(Math.random()-.5)*L.R,L.cy+(Math.random()-.5)*L.R,b.c,5,300,.9);snd.hit()}continue}
  for(let j=0;j<5;j++){const t0=Math.max(0,b.t-j*.055),t1=Math.max(0,t0-.06),p=pos(t0),q=pos(t1);put((p[0]+q[0])/2,(p[1]+q[1])/2,Math.hypot(p[0]-q[0],p[1]-q[1])+8,5*b.z*(1-j*.15),Math.atan2(p[1]-q[1],p[0]-q[0]),3,0,b.c,2.4-j*.4)}const h=pos(b.t);put(h[0],h[1],30*b.z,30*b.z,0,2,0,b.c,1.2)}
 coreShow=Math.max(0,coreShow);if(g&&!bolts.length&&!later.length&&g.phase==='play')coreShow+=(g.core/g.coreMax-coreShow)*Math.min(1,dt*10);
 for(let i=parts.length-1;i>=0;i--){const p=parts[i];p.t+=dt;if(p.t>=p.l){parts.splice(i,1);continue}const dr=Math.exp(-dt*3.4);p.vx*=dr;p.vy=p.vy*dr+dt*(p.g||90);p.x+=p.vx*dt;p.y+=p.vy*dt;put(p.x,p.y,(5+Math.hypot(p.vx,p.vy)*.045)*p.z,3.4*p.z,Math.atan2(p.vy,p.vx),3,0,p.c,(1-p.t/p.l)*1.8)}
 const wv=[];for(let i=waves.length-1;i>=0;i--){const w=waves[i];w.t+=dt;if(w.t>w.l){waves.splice(i,1);continue}const k=1-w.t/w.l,r=w.t*w.sp;wv.push(w.x,w.y,r,w.s*k*(calm?.2:1));if(r>4)put(w.x,w.y,r*1.05,r*1.05,0,4,0,w.s>1?[1,1,1]:A,k*k*.5*Math.min(1,w.s),.95,Math.min(.4,7/r))}
 while(wv.length<16)wv.push(0);return wv}

function label(s,x,y,z,c,glow=c){c2.font=`italic 900 ${z}px ${FONT}`;c2.lineJoin='round';c2.lineWidth=z*.2;c2.strokeStyle='rgba(3,4,12,.8)';c2.strokeText(s,x,y);c2.shadowColor=rgb(glow);c2.shadowBlur=14;c2.fillStyle=rgb(c);c2.fillText(s,x,y);c2.shadowBlur=0}
function drawText(g,dt){const{W,H}=view;c2.clearRect(0,0,W,H);c2.textAlign='center';c2.textBaseline='middle';c2.globalAlpha=1;wantPop*=Math.exp(-dt*6);
 if(g&&g.phase==='play'){const w=g.rule.want;if(w&&coreIn>.6){const ok=g.chain.length===w;label(String(w),L.cx,L.cy+2,L.R*(1.05+.35*wantPop+(ok?.12*Math.sin(T*22):0)),ok?[1,.9,.55]:[1,1,1],ok?PAL.c:TINT[S.corp])}
  const K=g.rule.lock;if(K)for(const[i,id]of K.ids.entries()){const m=g.node(id);if(m&&(m.linked||K.shown&&i<K.lit)){const[x,y]=cellXY(m.cell);label(String(i+1),x+L.cell*.30,y-L.cell*.28,17,[1,1,1],GOLD)}}
  for(const m of g.nodes)if(m.kind==='bar'){const[x,y]=cellXY(m.cell);label(String(m.v),x,y+2,15+m.v*1.6,m.v>=6?[1,1,1]:[1,.93,.75],m.v>=6?PAL.c:[.5,.3,.1])}
  if(g.rule.power>1&&coreIn>.6)label('\u00d7'+g.rule.power.toFixed(1),L.cx,L.cy,24+4*g.rule.heat,[1,.95,.85],EMBER);
  for(const m of g.nodes)if(m.kind==='src'||m.kind==='dst'){const[x,y]=cellXY(m.cell);if(!m.linked)label(m.kind==='src'?'IN':'OUT',x,y+(m.kind==='src'?L.cell*.36:0),m.kind==='src'?13:17,[1,1,1],m.kind==='src'?PAL.a:PAL.c)}
  if(g.rule.shut>0||g.rule.open>0){label((S.corp==='aurum'?'':'\u00d72 ')+Math.ceil((g.rule.open||g.rule.shut)*10)/10,L.cx,L.cy,26,[1,.9,.6],PAL.c)}
  if(g.chain.length&&S.finger&&(g.chain.length>1||w)){const n=g.chain.length,x=Math.max(46,Math.min(W-46,S.finger.x)),y=Math.max(L.by-6,S.finger.y-84),z=26+Math.min(26,n*3);label(w?n+'/'+w:n,x,y,z,w&&n===w?[1,.9,.5]:w&&n>w?[1,.5,.55]:[1,1,1],PAL.a);
   if(g.job.unit==='damage'&&!w){c2.font=`italic 800 13px ${FONT}`;c2.fillStyle=rgb(PAL.c);c2.fillText('\u00d7'+g.mult.toFixed(1),x,y+z*.5+9)}}}
 for(let i=texts.length-1;i>=0;i--){const t=texts[i];t.t+=dt;if(t.t>t.l){texts.splice(i,1);continue}const k=t.t/t.l,s=k<.12?1.5-k/.12*.5:1;c2.globalAlpha=k<.65?1:1-(k-.65)/.35;c2.font=`italic 900 ${t.z}px ${FONT}`;const hw=c2.measureText(t.s).width/2+10;label(t.s,Math.max(hw,Math.min(W-hw,t.x)),t.y+t.vy*k,t.z*s,mix(t.c,[1,1,1],.4),t.c)}
 c2.globalAlpha=1}

/** Time runs slower for a beat on heavy hits. Returns the time the engine should get. */
export function pull(dt){if(stop<=0)return dt;stop-=dt;return dt*.12}
export function draw(dt){T+=dt;begin();let g=S.G;const{W,H}=view,c=TINT[S.corp];recoilV+=(-recoil*900-recoilV*26)*dt;recoil=calm?0:Math.max(-14,Math.min(14,recoil+recoilV*dt));
 feverV+=((g?.fever>0?1:0)-feverV)*Math.min(1,dt*7);danger+=((g?.phase==='play'?Math.max(0,1-g.ram/g.ramMax/.3):0)-danger)*Math.min(1,dt*4);dim+=((g?.rule.dark?1:0)-dim)*Math.min(1,dt*3);
 warpGo=Math.max(0,warpGo-dt*.62);warp+=(warpGo*(calm?.3:1)-warp)*Math.min(1,dt*7);camZ+=dt*(.35+feverV*1.6+warp*26+(g?.holding?.06*g.chain.length:0));
 for(let i=later.length-1;i>=0;i--){const l=later[i];l.t-=dt;if(l.t<=0){later.splice(i,1);l.f()}}
 g=S.G; // one of those may have ended the job
 flash*=Math.exp(-dt*7);ca*=Math.exp(-dt*5);shake*=Math.exp(-dt*9);coreHit*=Math.exp(-dt*9);shardT+=dt;
 const A=mix(PAL.a,PAL.c,feverV),off=[(Math.random()-.5)*shake,(Math.random()-.5)*shake+recoil];
 if(shardT<1.2){const k=shardT/1.2;put(L.cx,L.cy,L.R*5,L.R*5,0,4,0,c,(1-k)*1.6,k,.05);put(L.cx,L.cy,L.R*6*(.4+k),L.R*6*(.4+k),0,2,0,[1,1,1],(1-k)*(1-k)*1.3)}
 if(g){if(g.phase!=='won')drawCore(g,dt);drawBoard(g,dt)}else drawProps();
 const wv=drawFx(g,dt,A),k=1-.72*dim,t=v=>v.map(x=>x*k);
 render({vp:g?[L.cx+off[0]*.4,L.cy+off[1]*.4,L.R*1.5]:[W/2,H*.3,120],board:g?[W/2,L.by+L.S/2,L.S/2,L.S/2]:[W/2,H*3,L.S/2,L.S/2],cA:t(mix(c,PAL.c,feverV)),cB:t(mix(c,PAL.b,.45)),cC:PAL.c,A,time:T,camZ,warp,fever:feverV,danger:danger*(.75+.25*Math.sin(T*7)),seed:g?g.job.id:S.corp.length,shake:off,wv,ca,flash,flashC,desat:S.over?.55:0});
 drawText(g,dt)}
export const beatOf=()=>(S.G?S.G.chain.length/8+feverV*.6:0);
