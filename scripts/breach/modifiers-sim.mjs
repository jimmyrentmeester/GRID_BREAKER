// What every run modifier (Core/Models/RunModifier.swift) costs a bot, and what it pays:
//   node scripts/breach/modifiers-sim.mjs [runs]
import {CFG} from './engine.mjs';import {play,P} from './sim.mjs';
const MODS={noFever:[{heatPerLink:0},.5],firewallStorm:[{firewallChance:.15,firewallPerLayer:.03,firewallMax:.36,firewallLife:4.2},.4],
 suddenDrain:[{drain:1.4},.5],shortFuse:[{baseLife:2.2,minLife:1.05},.4]};
const all=[Object.assign({},...Object.values(MODS).map(m=>m[0])),Object.values(MODS).reduce((a,m)=>a+m[1],0)];
const runs=+process.argv[2]||40,med=a=>a.sort((x,y)=>x-y)[a.length>>1],pays=s=>3.2*s**.55;
for(const skill of ['casual','good','swiper']){let base;
 for(const [name,[cfg,bonus]] of [['none',[{},0]],...Object.entries(MODS),['all',all]]){
  const R=[];for(let s=1;s<=runs;s++)R.push(play(s,P[skill],{cfg:{...CFG,...cfg}},400));
  const score=med(R.map(r=>r.score)),cr=pays(score)*(1+bonus);base??=cr;
  console.log(skill.padEnd(7),name.padEnd(14),'seconds',Math.round(med(R.map(r=>r.t))),'layer',med(R.map(r=>r.layer)),'score',score,'credits',Math.round(cr),`(${Math.round(cr/base*100)}%)`)}}
