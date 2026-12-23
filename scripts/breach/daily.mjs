// DAILY HACK: one BREACH run a day, the same for everyone. Every layer opens with the same
// daemons, every draft offers the same exploits, the deck is a standard one, and each
// weekday has a rule of its own. Mirrored by Core/Models/DailyHack.swift and the engine.
import {Breach,CFG,EXPLOITS,EXPLOIT_IDS,RNG} from './engine.mjs';
import {Lights,Wires,Floor,Cold} from './takedown.mjs';

export const DECK={ramBonus:4,linkBonus:.05,ghosts:1,feverBonus:1};

const NONE={tick:()=>[],bonus:()=>1};
/** Monday to Sunday. `cfg` changes numbers, `make` adds moving parts to every layer. */
export const TWISTS=[
 {id:'floor',make(g){const F=new Floor(g,1.6);return{floor:F,tick:dt=>F.tick(dt),bonus:()=>1}}},
 {id:'gold',cfg:{cache:.28,baseLife:3.1}},
 {id:'lights',make(g){const L=new Lights(g,.45);L.add(1.3,.8);if(g.cols>4)L.add(1.6,.8);
  return{lights:L,tick:dt=>L.tick(dt),bonus:hit=>1+hit.filter(n=>L.lit(n.cell)).length/hit.length}}},
 {id:'swarm',cfg:{worm:.45,wormFrom:1,wormHop:.65}},
 {id:'cold',make(g){const C=new Cold(g,4.5);return{cold:C,tick:dt=>C.tick(dt),bonus:()=>C.take()}}},
 {id:'wires',cfg:{sweepFrom:99,clutchWindow:.5,clutchMult:2.5},make(g){const W=new Wires(g,g.isBoss?2.6:3.8);return{tick:dt=>W.tick(dt),bonus:()=>1}}},
 {id:'dark',cfg:{firewallChance:.08,firewallLife:4.5},make(){let t=1.2;return{dark:true,tick(dt){t+=dt;if(t<3.4)return[];t=0;return[{t:'ping'}]},bonus:()=>1}}}];

/** Days since 1970-01-01, so Monday is 0 after the shift. */
export const twistOf=(y,m,d)=>TWISTS[(Math.floor(Date.UTC(y,m-1,d)/864e5)+3)%7];
export const seedOf=(y,m,d)=>y*10000+m*100+d;

export class Daily extends Breach{
 constructor({seed,twist,deck=DECK}){super({seed,...deck,cfg:{...CFG,...twist.cfg}});this.day=seed;this.twist=twist;this.layer=0;this.enterLayer()}
 /** What you did in one layer never changes how the next one opens. */
 enterLayer(){if(this.day!==undefined)this.rng=new RNG(this.day*1000+this.layer+1);super.enterLayer();if(this.day!==undefined)this.rule=this.twist.make?.(this)??NONE}
 tick(dt){const playing=this.phase==='play',ev=super.tick(dt);if(playing&&this.phase==='play')ev.push(...this.rule.tick(dt),...this.checkRAM());return ev}
 twistBonus(hit){return this.rule?.bonus(hit)??1}
 /** One order per layer for all twelve exploits; you get the first three you can still use. */
 rollDraft(){const rng=new RNG(this.day*1000+500+this.layer),pool=[...EXPLOIT_IDS],order=[];while(pool.length)order.push(pool.splice(rng.int(pool.length),1)[0]);
  return order.filter(k=>this.lv(k)<EXPLOITS[k].max&&!(k==='reboot'&&this.rebootUsed)).slice(0,3)}
}
