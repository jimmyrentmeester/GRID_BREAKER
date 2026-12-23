// Bots that play whole PROTOCOL runs, to set how fast it gets harder.
//   node scripts/breach/protocol-sim.mjs [runs]
import {Protocol} from './protocol.mjs';import {JOBS} from './takedown.mjs';import {pilot,SKILL} from './takedown-sim.mjs';

/** Plays until the RAM is gone. `io` receives the touches, `step` the time, `pick` the choice in a draft. */
export function play(g,skill,seed,{io=g,step=()=>g.tick(1/60),pick=i=>g.pick(i),cap=900}={}){
 let r=(seed*48611)%2147483647||1,hand=pilot(g,SKILL[skill],seed,io),depth=1;const rnd=()=>(r=r*48271%2147483647)/2147483647,jobs=[];let t0=0;
 while(g.phase!=='over'&&g.clock<cap){step();
  if(g.phase==='draft'){jobs.push({name:g.job.name,t:g.clock-t0});t0=g.clock;pick(g.draft.length?Math.floor(rnd()*g.draft.length):0);hand=pilot(g,SKILL[skill],seed+ ++depth,io)}else hand()}
 return{t:g.clock,depth:g.depth,score:g.score,jobs,last:g.job.name}}

if(globalThis.process?.argv[1]?.endsWith('protocol-sim.mjs')){const N=+process.argv[2]||40,q=(a,f)=>a.sort((x,y)=>x-y)[Math.floor((a.length-1)*f)];
 for(const [name,cleared] of [['HALCYON',[]],['all',JOBS.map(j=>j.id)]])for(const skill of Object.keys(SKILL)){
  const R=[];for(let s=1;s<=N;s++)R.push(play(new Protocol({seed:s,cleared}),skill,s));
  const by={},end={};for(const x of R){for(const j of x.jobs)(by[j.name]??=[]).push(j.t);end[x.last]=(end[x.last]||0)+1}
  console.log(name.padEnd(8),skill.padEnd(7),'s',[.1,.5,.9].map(f=>Math.round(q(R.map(x=>x.t),f))).join('/'),'layer',[.1,.5,.9].map(f=>q(R.map(x=>x.depth),f)).join('/'),'score',q(R.map(x=>x.score),.5));
  console.log('   per job',Object.entries(by).map(([k,v])=>k+' '+Math.round(q(v,.5))).join(', '),'\n   ended in',Object.entries(end).map(([k,v])=>k+' '+v).join(', '))}}
