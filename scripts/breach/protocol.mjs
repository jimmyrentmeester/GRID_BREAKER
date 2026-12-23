// PROTOCOL: a run of TAKEDOWN jobs. Every layer is another job, an exploit in between, a
// boss every fourth layer, until the RAM is gone. Mirrored by Core/Engine/ProtocolRules.swift.
import {RNG} from './engine.mjs';
import {Takedown,BASE,CORPS,JOBS,job as jobOf} from './takedown.mjs';

/** `share` is the part of the campaign goal a job starts with. Points: 500 for the first job, 100 more for each next one. */
export const RUN={every:4,refill:12,share:{job:.45,boss:.42},growth:{damage:1.13,count:1.05},worth:500,worthStep:100,bossWorth:2,clean:.25};
/** HALCYON's jobs are always in; the rest joins once beaten in the campaign. */
export const OPEN=[1,2,3,4];
const defencesOf=corp=>JOBS.filter(j=>j.corp===corp&&j.off).map(j=>j.off);
const pw=(b,n)=>{let r=1;for(let i=0;i<n;i++)r*=b;return r};

export class Protocol extends Takedown{
 constructor({seed=1,cleared=[],deck={}}={}){
  super(jobOf(1),{seed});this.deck=deck;this.linkBonus=deck.linkBonus??0;this.deckGhosts=deck.ghosts??0;this.feverBonus=deck.feverBonus??0;
  this.ramMax=this.c.ramBase+(deck.ramBonus??0);this.ram=this.ramMax;this.ex={};this.rng=new RNG(seed);this.nextID=1;
  this.pool=JOBS.filter(j=>OPEN.includes(j.id)||cleared.includes(j.id));this.bags={job:[],boss:[]};this.last={};
  this.depth=0;this.banked=0;this.reach=0;this.cutsBefore=0;this.plan();this.next()}
 draw(kind){let bag=this.bags[kind];if(!bag.length)bag=this.bags[kind]=this.pool.filter(j=>!!j.boss===(kind==='boss'));
  const o=bag.length>1?bag.filter(j=>j.id!==this.last[kind]):bag,j=o[this.rng.int(o.length)];this.last[kind]=j.id;bag.splice(bag.indexOf(j),1);return j}
 get worth(){return(RUN.worth+RUN.worthStep*(this.depth-1))*(this.job.boss?RUN.bossWorth:1)}
 /** Draws the job after this one, so the draft can say what is coming. */
 plan(){const depth=this.depth+1,boss=depth%RUN.every===0,base=this.draw(boss?'boss':'job');
  const goal=Math.max(1,Math.round(base.goal*RUN.share[boss?'boss':'job']*pw(base.unit==='damage'?RUN.growth.damage:RUN.growth.count,depth-1)));
  // the first boss has lost its defences, every next one keeps one more
  const up=boss?defencesOf(base.corp):[],keep=boss?Math.min(3,depth/RUN.every-1):0;while(up.length>keep)up.splice(this.rng.int(up.length),1);
  this.upcoming={job:{...base,goal,tier:base.tier+depth-1},up}}
 /** Puts that job on the board. RAM, exploits, heat and weapon carry on. */
 next(){const{job,up}=this.upcoming;this.depth++;
  this.c={...BASE,...job.cfg};this.nodes=[];this.chain=[];this.holding=false;this.inside=-1;this.sweeps=[];this.spawnT=this.phaseT=0;this.phase='play';
  this.reach=0;this.cutsBefore=this.stats.cuts;this.start(job,up)}
 resolve(circuit){const ev=super.resolve(circuit);if(this.phase==='breach')this.finish(ev);else this.count();return ev}
 /** Points follow the job: healing never takes any back, and damage beside the point earns none. */
 count(){this.reach=Math.max(this.reach,Math.floor(this.worth*(this.coreMax-this.core)/this.coreMax));this.score=this.banked+this.reach}
 finish(ev){const clean=this.stats.cuts===this.cutsBefore,bonus=clean?Math.round(this.worth*RUN.clean):0;
  this.banked+=this.worth+bonus;this.reach=0;this.score=this.banked;this.ram=Math.min(this.ramMax,this.ram+RUN.refill);
  if(this.job.boss)this.weapon=CORPS.find(c=>c.id===this.job.corp).weapon;ev.at(-1).bonus=bonus}
 tick(dt){const ev=super.tick(dt);if(this.phase!=='won')return ev;this.phase='draft';this.draft=this.rollDraft();this.plan();return[{t:'draft'}]}
 pick(i){if(this.phase!=='draft')return[];const k=this.draft[i];if(!k&&this.draft.length)return[];if(k)this.ex[k]=this.lv(k)+1;if(k==='buffer'){this.ramMax+=5;this.ram=Math.min(this.ramMax,this.ram+5)}
  this.draft=[];this.next();return[{t:'layer',layer:this.depth,picked:k}]}
}
