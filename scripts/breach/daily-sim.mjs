// Bots on every daily rule, to keep the seven days about equally long.
//   node scripts/breach/daily-sim.mjs [runs]
import {Daily,TWISTS} from './daily.mjs';import {SKILL,pilot} from './takedown-sim.mjs';
import {Breach} from './engine.mjs';

/** A whole run. Unlike the campaign's bots, this one also stops halfway when it freezes.
 * `io` receives the touches; `pick` chooses from the draft. */
export function play(g,skill,seed,{io=g,step=()=>g.tick(1/60),pick=i=>g.pick(i),cap=900}={}){
 g.job={rule:g.twist?.id==='wires'?'aimed':''};g.rule??={};
 let r=seed*131%2147483647||1;const rnd=()=>(r=r*48271%2147483647)/2147483647;const drafts=[];
 const hand=pilot(new Proxy(g,{get:(t,k)=>k==='rule'?(t.rule??{}):typeof t[k]==='function'?t[k].bind(t):t[k]}),SKILL[skill],seed,io);
 while(g.phase!=='over'&&g.clock<cap){step();if(g.phase==='draft'){drafts.push([...g.draft]);pick(g.draft.length?Math.floor(rnd()*g.draft.length):0)}else{const c=g.rule?.cold;if(!g.holding||!c||c.state==='calm'||c.state==='warn'&&c.t<.7)hand()}}
 return{g,drafts}}

if(process.argv[1]?.endsWith('daily-sim.mjs')){const N=+process.argv[2]||40,med=a=>a.sort((x,y)=>x-y)[a.length>>1];
 for(const twist of [null,...TWISTS]){const cells=['casual','good','strong','swiper'].map(k=>{const R=[];for(let s=1;s<=N;s++)R.push(play(twist?new Daily({seed:20270000+s,twist}):new Breach({seed:s}),k,s).g);
   return`${k} ${med(R.map(g=>g.clock)).toFixed(0)}s L${med(R.map(g=>g.layer))} ${med(R.map(g=>g.score))} cuts ${med(R.map(g=>g.stats.cuts))}`});
  console.log((twist?.id??'plain').padEnd(8),cells.join(' | '))}}
