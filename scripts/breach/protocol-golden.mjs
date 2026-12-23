// Records whole PROTOCOL runs (inputs + checkpoints + jobs + drafts):
//   node scripts/breach/protocol-golden.mjs scripts/enginecheck/protocol_golden.json
import {Protocol} from './protocol.mjs';import {JOBS} from './takedown.mjs';import {play} from './protocol-sim.mjs';import {writeFileSync} from 'fs';
const q=v=>Math.round(v*1000)/1000,ALL=JOBS.map(j=>j.id),DECK={ramBonus:4,linkBonus:.05,ghosts:1,feverBonus:1};
// A new player, everything unlocked, half of it, and a long run that meets bosses with defences.
const PLAN=[['casual',4,[],{}],['good',2,[],{},140],['swiper',9,ALL,DECK,120],['good',12,ALL,{}],['casual',21,[5,6,7,8,9],DECK]];
const runs=PLAN.map(([skill,seed,cleared,deck,cap])=>{const g=new Protocol({seed,cleared,deck}),ops=[],checks=[],drafts=[],jobs=[[g.job.id,g.coreMax,...g.up]];let n=0;
 const log=a=>{ops.push(a);if(++n%60===0)checks.push([ops.length,g.score,g.depth,g.core,g.nodes.length,g.chain.length,g.ram,g.heat,g.stats.cuts,g.nodes.reduce((h,m)=>(h*31+m.cell*7+m.id)%1000003,7)])};
 const io={press(x,y){x=q(x);y=q(y);g.press(x,y);log([1,x,y])},move(x,y){x=q(x);y=q(y);g.move(x,y);log([2,x,y])},release(){g.release();log([3])}};
 const step=()=>{g.tick(1/60);const l=ops.at(-1);if(l?.[0]===0&&checks.at(-1)?.[0]!==ops.length)l[1]++;else log([0,1])};
 play(g,skill,seed,{io,step,cap,pick(i){drafts.push([...g.draft]);g.pick(i);log([4,i]);jobs.push([g.job.id,g.coreMax,...g.up])}});
 console.log(skill.padEnd(7),'layer',g.depth,'score',g.score,'ops',ops.length,'weapon',g.weapon);
 return{seed,cleared,deck:{ramBonus:0,linkBonus:0,ghosts:0,feverBonus:0,...deck},ops,checks,drafts,jobs:jobs.map(([id,goal,...up])=>({id,goal,up:up.sort()})),
  final:{over:g.phase==='over',score:g.score,layer:g.depth,clock:g.clock,ram:g.ram,cuts:g.stats.cuts,bestChain:g.stats.bestChain,weapon:g.weapon}}});
writeFileSync(process.argv[2],JSON.stringify({dt:1/60,runs}));
