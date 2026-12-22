// Records bot games (inputs + checkpoints) for scripts/enginecheck/takedown.swift:
//   node scripts/breach/takedown-golden.mjs scripts/enginecheck/takedown_golden.json
import {Breach} from './engine.mjs';import {Takedown,JOBS,DEFENCES} from './takedown.mjs';import {pilot,SKILL} from './takedown-sim.mjs';import {writeFileSync} from 'fs';
const q=v=>Math.round(v*1000)/1000,all=c=>JOBS.filter(j=>j.corp===c&&j.off).map(j=>j.off);
// every rule once, every boss with and without its defences, every weapon at least once
const PLAN=JOBS.flatMap(j=>j.boss?[[j,'good',3,{defences:all(j.corp)}],[j,'casual',5,{defences:all(j.corp),weapon:'stasis'}],
  [j,'strong',7,{defences:all(j.corp).slice(0,1),ex:{amp:1,leech:1,fork:2,cold:1},weapon:{argus:'overseer',hydra:'fang',midas:'touch',zero:'fang'}[j.rule]}]]
 :[[j,j.id%2?'good':'casual',j.id,{ex:{ghost:1,reboot:1}}],[j,'casual',j.id+20,{weapon:'overseer',ex:{buffer:1,honeypot:1,circuit:1}}]]);
const runs=PLAN.map(([j,skill,seed,opt])=>{const g=new Takedown(j,{seed,...opt}),ops=[],checks=[];let n=0;
 const log=a=>{ops.push(a);if(++n%60===0)checks.push([ops.length,g.core,g.nodes.length,g.chain.length,g.ram,g.heat,g.stats.cuts,g.nodes.reduce((h,m)=>(h*31+m.cell*7+m.id)%1000003,7)])};
 const act=pilot(g,SKILL[skill],seed,{press(x,y){x=q(x);y=q(y);g.press(x,y);log([1,x,y])},move(x,y){x=q(x);y=q(y);g.move(x,y);log([2,x,y])},release(){g.release();log([3])}});
 const step=()=>{g.tick(1/60);const l=ops.at(-1);if(l?.[0]===0&&checks.at(-1)?.[0]!==ops.length)l[1]++;else log([0,1])};
 let t=0;while(g.phase==='play'&&t++<14400){step();act()}
 while(g.phase==='breach')step();
 console.log(j.name.padEnd(12),skill.padEnd(7),g.phase,g.clock.toFixed(1),'ops',ops.length);
 return{job:j.id,seed,weapon:opt.weapon??null,defences:opt.defences??[],exploits:opt.ex??{},ops,checks,final:{won:g.phase==='won',core:g.core,clock:g.clock,ram:g.ram,cuts:g.stats.cuts,bestChain:g.stats.bestChain}}});
writeFileSync(process.argv[2],JSON.stringify({dt:1/60,runs}));
