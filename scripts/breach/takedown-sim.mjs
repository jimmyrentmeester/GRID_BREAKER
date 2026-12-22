// Bots that play every TAKEDOWN job, to set goals and par times.
//   node scripts/breach/takedown-sim.mjs [runs]
import {Takedown,JOBS,starsFor} from './takedown.mjs';

export const SKILL={casual:{react:.42,think:.16,speed:5,goal:4,err:.08},good:{react:.28,think:.07,speed:8,goal:5,err:.02},strong:{react:.2,think:.03,speed:11,goal:7,err:.005},swiper:{react:.25,think:.04,speed:9,goal:7,err:.01,min:4}};

/** One bot at the controls of `g`. Call the result after every tick; `io` receives its touches. */
export function pilot(g,p,seed,io=g){const j=g.job,R=g.rule,dt=1/60;let rx=.8,pos={x:2,y:2},path=[],down=false,r=(seed*7919)%2147483647||1;
 const rnd=()=>(r=r*48271%2147483647)/2147483647,lift=wait=>{if(g.holding)io.release();down=false;path=[];rx=wait};
 return()=>{if(g.phase!=='play')return;
  if(down&&!g.holding){down=false;path=[];rx=p.react}
  rx-=dt;if(rx>0)return;
  const n=g.cols,cen=i=>({x:i%n+.5,y:Math.floor(i/n)+.5}),here=Math.floor(pos.y)*n+Math.floor(pos.x),len=g.chain.length,first=len?g.node(g.chain[0]):null;
  const free=g.nodes.filter(m=>!m.linked&&m.kind!=='firewall'&&!m.fixed);
  const tails=(R.snakes?.list??[]).map(s=>g.node(R.snakes.tail(s))).filter(Boolean);
  if(!path.length){
   const hot=R.lights&&R.lights.seen>.35,lane=g.sweeps.some(s=>!s.fired&&s.t>.5&&g.chain.some(id=>g.onLine(g.node(id).cell,s)));
   if(R.cold&&(R.cold.state==='frozen'||R.cold.state==='warn'&&R.cold.t>.65))return; // stand still
   const late=g.sweeps.some(s=>!s.fired&&s.t>=g.c.sweepWarn-g.c.clutchWindow+.12&&g.chain.some(id=>g.onLine(g.node(id).cell,s)));
   const keys=R.lock?.ids.length?R.lock:null,wires=j.rule==='tripwire';
   if(p.patient&&keys&&!down&&keys.t<keys.pace*keys.ids.length+.2)return; // an example watches the keys first
   const want=R.want||0,loop=j.rule==='infection';let pool=free;
   if(keys&&(!keys.shown||keys.lit===keys.ids.length)&&keys.t>=keys.pace*keys.ids.length+(keys.hide?.2:-9)&&(!down||keys.next>0)){pool=[g.node(keys.ids[keys.next])];
    if(!down){pos=cen(pool[0].cell);io.press(pos.x,pos.y);down=true;rx=p.react*.5;return}}
   else if(R.top){const b=g.nodes.filter(m=>m.kind==='bar'&&!m.linked&&m.v>=3);if(b.length)pool=b;else if(down){lift(p.react*.6);return}else if(rnd()<.97)return}
   if(down){if(wires){if(late&&len>=2){lift(p.react*.5);return}if(len>=p.goal+2||!pool.length)return}
    if((hot||lane&&!wires)&&!(want&&want!==len)||hot){lift(p.react*.5);return}
    if(want?len===want:loop?false:R.carrying?.()?false:tails.length||keys?.next||wires?false:len>=p.goal||g.ram<2.5){lift(p.react*.6);return}
    if(loop&&len>=g.circuitMin())pool=[first];
    if(R.carrying?.()&&(len>p.goal||!free.length||g.ram<3))pool=[g.nodes.find(m=>m.kind==='dst')];
    if(tails.length){const s=R.snakes.list.find(s=>s.ids.some(id=>g.node(id).linked));if(s)pool=[g.node(R.snakes.tail(s))].filter(Boolean);else pool=tails;if(!pool.length||(!s&&len>2&&false)){lift(p.react*.6);return}}
    if(!pool.length){if(want||loop){if(rnd()<.02)lift(p.react)}else if(!p.min||len>=p.min&&rnd()<.02)lift(p.react*.6);return}
   }else{if(R.carrying)pool=g.nodes.filter(m=>m.kind==='src');else if(tails.length)pool=tails;if(!pool.length)return;
    const near=m=>{const q=cen(m.cell);return Math.hypot(q.x-pos.x,q.y-pos.y)+Math.min(9,m.life)*.6+(R.lights?.lit(m.cell)?9:0)};
    const b=pool.reduce((a,m)=>near(m)<near(a)?m:a);pos=cen(b.cell);io.press(pos.x,pos.y);down=true;rx=p.react*.5;return}
   // breadth-first to the nearest target; walls, heads and wrong segments are in the way
   const bad=new Set(g.nodes.filter(m=>m.kind==='firewall').map(m=>m.cell)),skip=new Set(want&&len+1>want?free.map(m=>m.cell):keys?.next?keys.ids.slice(keys.next+1).map(id=>g.node(id).cell):[]),goal=new Set(pool.map(m=>m.cell)),prev={[here]:-1},q=[here];let hit=-1;
   while(q.length){const c=q.shift();if(c!==here&&goal.has(c)){hit=c;break}const cr=Math.floor(c/n),cc=c%n;
    for(let dy=-1;dy<=1;dy++)for(let dx=-1;dx<=1;dx++){const Y=cr+dy,X=cc+dx,k=Y*n+X;if(Y<0||X<0||Y>=n||X>=n||(!dx&&!dy)||k in prev||skip.has(k)||(bad.has(k)&&rnd()>p.err))continue;prev[k]=c;q.push(k)}}
   if(hit<0){if(rnd()<(p.min?.02:.06))lift(p.react);return}
   while(hit!==here){path.unshift(cen(hit));hit=prev[hit]}rx=p.think;return}
  const w=path[0],d=Math.hypot(w.x-pos.x,w.y-pos.y),s=p.speed*dt;if(d<=s){pos=w;path.shift()}else pos={x:pos.x+(w.x-pos.x)/d*s,y:pos.y+(w.y-pos.y)/d*s};io.move(pos.x,pos.y)}}
export function play(j,p,opt,cap=240){const g=new Takedown(j,opt),act=pilot(g,p,opt.seed);let t=0;while(g.phase==='play'&&t<cap){t+=1/60;g.tick(1/60);act()}
 return{won:g.phase==='breach'||g.phase==='won',t:g.clock,left:g.core/g.coreMax,cuts:g.stats.cuts,stars:starsFor(j,g)}}

if(globalThis.process?.argv[1]?.endsWith('takedown-sim.mjs')){const N=+process.argv[2]||40;
 const row=(name,j,opt)=>{const cells=Object.entries(SKILL).map(([k,p])=>{const R=[];for(let s=1;s<=N;s++)R.push(play(j,p,{seed:s,...opt}));const w=R.filter(r=>r.won),q=f=>{const v=w.map(r=>r.t).sort((a,b)=>a-b);return v.length?v[Math.floor((v.length-1)*f)].toFixed(0):'-'};
   return`${k} ${Math.round(w.length/N*100)}% ${q(.1)}/${q(.5)}/${q(.9)}s cuts ${(R.reduce((a,r)=>a+r.cuts,0)/N).toFixed(1)} left ${(R.reduce((a,r)=>a+r.left,0)/N).toFixed(2)} ★${(R.reduce((a,r)=>a+r.stars,0)/N).toFixed(1)}`});console.log(name.padEnd(14),cells.join(' | '))};
 for(const j of JOBS){if(!j.boss){row(j.name,j,{});continue}
  const all=JOBS.filter(k=>k.corp===j.corp&&k.off).map(k=>k.off);row(j.name+' full',j,{defences:all});row(j.name+' bare',j,{defences:[],ex:{amp:1,leech:1,fork:1}});row(j.name+' weapon',j,{defences:[],ex:{amp:1,leech:1,fork:1},weapon:'overseer'});row(j.name+' other',j,{defences:[],ex:{amp:1,leech:1,fork:1},weapon:'touch'})}}
