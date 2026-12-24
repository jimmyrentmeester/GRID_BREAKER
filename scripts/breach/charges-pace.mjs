// How fast the rap sheet fills: bots play their first runs of BREACH, one after the other, as a new player.
// Goals come straight from Charge.swift. Watching is Witness.swift in short, for BREACH only.
//   node scripts/breach/charges-sim.mjs [careers] [runs]
import {readFileSync} from 'node:fs';
import {Breach} from './engine.mjs';import {play,P} from './sim.mjs';

const source=readFileSync(new URL('../../App/GRID_BREAKER/Core/Models/Charge.swift',import.meta.url),'utf8');
const CHARGES=[...source.matchAll(/Charge\(id: "(\w+)"[^]*?severity: \.(\w+)[^]*?tally: \.(\w+), goal: ([\d_]+)/g)].map(m=>({id:m[1],severity:m[2],tally:m[3],goal:+m[4].replace(/_/g,'')}));
const BOUNTY={petty:500,serious:1500,federal:4000};

// The bots never close a loop on purpose, people do once they know it: now and then a line of four or more becomes one.
let watch=()=>{},dice=()=>1;const LOOPS=.12;
for(const name of ['tick','move','press','release','pick']){const was=Breach.prototype[name];
 Breach.prototype[name]=function(...a){const ram=this.ram;
  const events=name==='release'&&this.phase==='play'&&this.holding&&this.chain.length>=this.circuitMin()&&dice()<LOOPS?this.resolve(true):was.apply(this,a);
  if(events?.length)watch(this,events,ram);return events}}

/** One player's first runs. Returns the ids filed in each run. */
function career(skill,seed,runs){const T={},filed=new Set(),out=[];let r=seed*7331%2147483647;dice=()=>(r=r*48271%2147483647)/2147483647;
 const raise=(k,v)=>{T[k]=Math.max(T[k]||0,v)},add=(k,v)=>{T[k]=(T[k]||0)+v};
 for(let run=0;run<runs;run++){let lines=0;const now=[];
  watch=(g,events,ram)=>{for(const e of events){
    if(e.t==='detonate'){lines++;add('links',e.n);raise('line',e.n);raise('burned',e.burned.length);if(e.circuit)add('loops',1);if(e.clutch)add('clutches',1);if(e.circuit&&e.clutch)raise('showOff',1)}
    if(e.t==='ghost')add('saves',1);
    if(e.t==='breach'){add('cores',1);if(lines===1)raise('oneLine',1);if(ram<1)raise('lastSecond',1)}
    if(e.t==='layer'){lines=0;raise('layer',e.layer);if(!g.stats.cuts)raise('cleanLayer',e.layer)}}
   raise('fevers',g.stats.fevers);if(g.stats.fevers>=12)raise('feverRush',1);raise('clutchesInRun',g.stats.clutches);raise('cutsInRun',g.stats.cuts);
   for(const c of CHARGES)if(!filed.has(c.id)&&(T[c.tally]||0)>=c.goal){filed.add(c.id);now.push(c.id)}};
  const k=Math.min(1,run/20);       // upgrades trickle in; the shield is among the first
  play(seed*1000+run,P[skill],{ramBonus:7.5*k,linkBonus:.125*k,ghosts:run<2?0:run<10?1:2,feverBonus:3.75*k},600);out.push(now)}
 return out}

const N=+process.argv[2]||20,RUNS=+process.argv[3]||12;
for(const skill of ['casual','good','swiper','strong']){const all=[];for(let s=1;s<=N;s++)all.push(career(skill,s,RUNS));
 const mean=i=>all.reduce((a,c)=>a+c[i].length,0)/N,most=i=>Math.max(...all.map(c=>c[i].length));
 console.log(skill.padEnd(7),'new per run',[...Array(RUNS).keys()].map(i=>mean(i).toFixed(1)).join(' '),'| most in run 1:',most(0),
  '| after all:',(all.reduce((a,c)=>a+c.flat().length,0)/N).toFixed(1),'charges, bounty',Math.round(all.reduce((a,c)=>a+c.flat().reduce((b,id)=>b+BOUNTY[CHARGES.find(c=>c.id===id).severity],0),0)/N));
 for(const i of [0,1,2]){const n={};for(const c of all)for(const id of c[i])n[id]=(n[id]||0)+1;
  console.log('   run',i+1,Object.entries(n).sort((a,b)=>b[1]-a[1]).map(([id,k])=>`${id} ${Math.round(k/N*100)}%`).join(', '))}}
