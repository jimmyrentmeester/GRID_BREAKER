// Records bot runs of every daily rule (inputs + checkpoints + drafts):
//   node scripts/breach/daily-golden.mjs scripts/enginecheck/daily_golden.json
import {Daily,TWISTS} from './daily.mjs';import {play} from './daily-sim.mjs';import {writeFileSync} from 'fs';
const q=v=>Math.round(v*1000)/1000;
// Every rule once per kind of player. The cap keeps the file small, one run goes on until it is over.
const PLAN=TWISTS.flatMap((twist,i)=>[[twist,'swiper',20270104+i,i===4?900:70],[twist,'casual',20271101+i,60]]);
const runs=PLAN.map(([twist,skill,seed,cap])=>{const g=new Daily({seed,twist}),ops=[],checks=[];let n=0;
 const log=a=>{ops.push(a);if(++n%60===0)checks.push([ops.length,g.score,g.layer,g.core,g.nodes.length,g.chain.length,g.ram,g.heat,g.stats.cuts,g.nodes.reduce((h,m)=>(h*31+m.cell*7+m.id)%1000003,7)])};
 const io={press(x,y){x=q(x);y=q(y);g.press(x,y);log([1,x,y])},move(x,y){x=q(x);y=q(y);g.move(x,y);log([2,x,y])},release(){g.release();log([3])}};
 const step=()=>{g.tick(1/60);const l=ops.at(-1);if(l?.[0]===0&&checks.at(-1)?.[0]!==ops.length)l[1]++;else log([0,1])};
 const {drafts}=play(g,skill,seed,{io,step,cap,pick(i){g.pick(i);log([4,i])}});
 console.log(twist.id.padEnd(7),skill.padEnd(7),'layer',g.layer,'score',g.score,'ops',ops.length);
 return{twist:TWISTS.indexOf(twist),seed,ops,checks,drafts,final:{over:g.phase==='over',score:g.score,layer:g.layer,clock:g.clock,ram:g.ram,cuts:g.stats.cuts,clutches:g.stats.clutches,bestChain:g.stats.bestChain}}});
writeFileSync(process.argv[2],JSON.stringify({dt:1/60,runs}));
