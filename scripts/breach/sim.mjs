import {Breach,CFG,EXPLOIT_IDS} from './engine.mjs';
// Bot: plans next target after a reaction delay, moves finger at speed, wants chains of `goal`, avoids walls via waypoints.
// With `min` the bot holds its line and waits for more daemons until it has that many links, as a good human does.
export function play(seed,p,opt={},cap=900){const g=new Breach({seed,...opt});let t=0,rx=0,pos={x:2,y:2},path=[],down=false,layers=[],lines=[],shots=0,t0=0;const dt=1/60;const fire=()=>{if(g.chain.length)shots++;g.release()};
 let r=seed*7919%2147483647;const rnd=()=>(r=r*48271%2147483647)/2147483647;
 while(g.phase!=='over'&&t<cap){t+=dt;g.tick(dt);
  if(g.phase==='draft'){layers.push(+(g.clock-t0).toFixed(0));t0=g.clock;lines.push(shots);shots=0;g.pick(Math.floor(rnd()*g.draft.length));down=false;path=[];rx=p.react;continue}
  if(g.phase!=='play')continue;if(down&&!g.holding){down=false;path=[];rx=p.react}
  rx-=dt;if(rx>0)continue;
  const n=g.cols,cen=i=>({x:i%n+.5,y:Math.floor(i/n)+.5}),walls=new Set(g.nodes.filter(m=>m.kind==='firewall').map(m=>m.cell));
  if(!path.length){const cand=g.nodes.filter(m=>!m.linked&&m.kind!=='firewall');
   const danger=g.sweeps.some(s=>!s.fired&&s.t>.5&&g.chain.some(id=>g.onLine(g.node(id).cell,s)));
   if(down&&(g.chain.length>=p.goal||danger||(!cand.length&&(p.min?g.chain.length>=p.min&&rnd()<.02:rnd()<.05))||g.ram<2.5)){fire();down=false;rx=p.react*.6;continue}
   if(!cand.length)continue;
   if(!down){let b=null,bs=1e9;for(const m of cand){const q=cen(m.cell),s=Math.hypot(q.x-pos.x,q.y-pos.y)+m.life*.6;if(s<bs){bs=s;b=m}}pos=cen(b.cell);g.press(pos.x,pos.y);down=true;rx=p.react*.5;continue}
   const src=Math.floor(pos.y)*n+Math.floor(pos.x),prev={[src]:-1},q=[src];let hit=-1;
   while(q.length){const c=q.shift();if(c!==src&&cand.some(m=>m.cell===c)){hit=c;break}const cr=Math.floor(c/n),cc=c%n;
    for(let dy=-1;dy<=1;dy++)for(let dx=-1;dx<=1;dx++){const R=cr+dy,C=cc+dx;if(R<0||C<0||R>=n||C>=n||(!dx&&!dy))continue;const k=R*n+C;if(k in prev||(walls.has(k)&&rnd()>p.err))continue;prev[k]=c;q.push(k)}}
   if(hit<0){if(p.min&&rnd()>.03)continue;fire();down=false;rx=p.react;continue}
   while(hit!==src){path.unshift(cen(hit));hit=prev[hit]}rx=p.think;continue}
  const w=path[0],d=Math.hypot(w.x-pos.x,w.y-pos.y),s=p.speed*dt;if(d<=s){pos=w;path.shift()}else pos={x:pos.x+(w.x-pos.x)/d*s,y:pos.y+(w.y-pos.y)/d*s};g.move(pos.x,pos.y)}
 return{t:g.clock,layer:g.layer,score:g.score,layers,lines,best:g.stats.bestChain,fev:g.stats.fevers,cuts:g.stats.cuts,circ:g.stats.circuits,clutch:g.stats.clutches}}
const P={tapper:{react:.32,think:.1,speed:6,goal:1,err:.05},casual:{react:.42,think:.16,speed:5,goal:3,err:.10},good:{react:.28,think:.07,speed:8,goal:5,err:.03},strong:{react:.2,think:.03,speed:11,goal:7,err:.01},swiper:{react:.25,think:.04,speed:9,goal:7,err:.02,min:4},greedy:{react:.42,think:.16,speed:5,goal:7,err:.1}};
export {P};
// Share of broken cores that fell to one or two lines: the pace check.
const share=R=>{const a=R.flatMap(r=>r.lines);return a.length?Math.round(a.filter(n=>n<=2).length/a.length*100):0};
if(process.argv[1]?.endsWith('sim.mjs'))for(const [k,p] of Object.entries(P)){const R=[];for(let s=1;s<=24;s++)R.push(play(s,p));R.sort((a,b)=>a.t-b.t);const m=f=>{const v=R.map(f).sort((a,b)=>a-b);return v[12].toFixed?+v[12].toFixed(1):v[12]};
 console.log(k.padEnd(8),'t',m(r=>r.t),'max',Math.round(R[23].t),'layer',m(r=>r.layer),'score',m(r=>r.score),'chain',m(r=>r.best),'fev',m(r=>r.fev),'cuts',m(r=>r.cuts),'clutch',R.reduce((a,r)=>a+r.clutch,0),'L-times',R[12].layers.join('/'),'L-lines',R[12].lines.join('/'),'in 1-2 lines',share(R)+'%')}
