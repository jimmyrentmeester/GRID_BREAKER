// TAKEDOWN: the campaign on the BREACH engine. Deterministic, no drawing, no DOM.
// A corp has three jobs and a boss. Every job is one rule on top of the same line, and
// takes one of the boss's defences offline. The boss can be attacked at any time.
import {Breach,CFG,EXPLOITS,EXPLOIT_IDS,RNG} from './engine.mjs';

const FOREVER=1e9;
// Everything a rule adds to a board: values for its own pieces, and no surprise lanes.
// Jobs are short, so the clock is kinder than in a BREACH run.
export const BASE={...CFG,ramBase:24,drain:.72,sweepFrom:99,pts:{...CFG.pts,src:0,dst:0,seg:15,key:20,bar:20,ice:0}};

export const CORPS=[
 {id:'halcyon',name:'HALCYON',trade:'Surveillance',line:'They watch nine billion people. Go look back.',boss:'ARGUS',weapon:'overseer'},
 {id:'helix',name:'HELIX',trade:'Living code',line:'Their security has a pulse. And an appetite.',boss:'HYDRA',weapon:'fang'},
 {id:'aurum',name:'AURUM',trade:'Private banking',line:'Every vault opens for the right pattern.',boss:'MIDAS',weapon:'touch'},
 {id:'kryos',name:'KRYOS',trade:'Cold storage',line:'Whole cities on ice. Bring heat.',boss:'ZERO',weapon:'stasis'}];

export const WEAPONS={
 overseer:{name:'OVERSEER',from:'ARGUS',detail:'At 5 links the world slows down for a moment.'},
 fang:{name:'HYDRA FANG',from:'HYDRA',detail:'Lines of 4 or more bite two extra daemons.'},
 touch:{name:'GOLDEN TOUCH',from:'MIDAS',detail:'The first daemon of every line turns to gold and pays 1 second of RAM.'},
 stasis:{name:'STASIS',from:'ZERO',detail:'Once per fight, a cut freezes and your line survives.'}};

// `off` names the boss defence that a job takes down.
export const JOBS=[
 {id:1,corp:'halcyon',name:'DEAD DROP',rule:'courier',cols:4,tier:1,goal:44,unit:'data',par:30,
  verb:'Carry the packet from IN to OUT in one line.',detail:'Every daemon on the way makes it worth more.',
  off:'unblinking',cfg:{firewallChance:.08}},
 {id:2,corp:'halcyon',name:'TUMBLERS',rule:'tumbler',cols:4,tier:2,goal:8,unit:'tumblers',par:32,
  verb:'Let go at exactly the number in the lock.',detail:'A closed loop opens any number.',
  off:'shield',cfg:{firewallChance:.05}},
 {id:3,corp:'halcyon',name:'SEARCHLIGHT',rule:'lights',cols:5,tier:2,goal:1300,unit:'damage',par:34,
  verb:'Keep your fingertip out of the light.',detail:'Daemons caught in the light hit twice as hard.',
  off:'secondEye',cfg:{firewallChance:.03}},
 {id:4,corp:'halcyon',name:'ARGUS',rule:'argus',boss:true,cols:5,tier:3,goal:3200,unit:'damage',par:60,
  verb:'The eye follows your finger. Stay ahead of it.',detail:'Hit it between looks.',cfg:{firewallChance:.03}},
 {id:5,corp:'helix',name:'QUARANTINE',rule:'infection',cols:5,tier:2,goal:44,unit:'spores',par:34,
  verb:'Close a loop to burn every spore on the grid.',detail:'They spread. Wait for more, but not too long.',
  off:'venom',cfg:{firewallChance:0,heatPerLink:0,targetBase:9,armored:0,cache:.03,spawn:.3}},
 {id:6,corp:'helix',name:'THE NEST',rule:'dark',cols:5,tier:2,goal:1500,unit:'damage',par:34,
  verb:'No lights. Your line is the lamp.',detail:'A pulse shows the whole floor every few seconds.',
  off:'dark',cfg:{firewallChance:.10,firewallLife:5.5}},
 {id:7,corp:'helix',name:'BROOD',rule:'brood',cols:5,tier:2,goal:150,unit:'segments',par:28,
  verb:'Start at the bright tail and follow the body.',detail:'Take a whole hatchling in one line and it counts double.',
  off:'brood',cfg:{firewallChance:.03,armored:0}},
 {id:8,corp:'helix',name:'HYDRA',rule:'hydra',boss:true,cols:5,tier:3,goal:5000,unit:'damage',par:50,
  verb:'Strip the body from the tail, then hit the heart.',detail:'Never touch the head.',cfg:{firewallChance:0,armored:0,targetBase:6}},
 {id:9,corp:'aurum',name:'COMBINATION',rule:'pattern',cols:4,tier:2,goal:36,unit:'keys',par:38,
  verb:'Watch the keys light up, then draw them in that order.',detail:'The order hides. A wrong key costs a second and shows it again.',
  off:'hidden',cfg:{firewallChance:.03,armored:0,targetBase:4}},
 {id:10,corp:'aurum',name:'INTEREST',rule:'interest',cols:5,tier:2,goal:150,unit:'gold',par:40,
  verb:'Bars grow until they are gone. Cash in late.',detail:'Three bars in one line count double.',
  off:'interest',cfg:{firewallChance:.07,armored:0,cache:0,targetBase:4}},
 {id:11,corp:'aurum',name:'TRIPWIRE',rule:'tripwire',cols:5,tier:2,goal:2400,unit:'damage',par:28,
  verb:'Let go just before a tripwire fires through your line.',detail:'Playing it safe hardly leaves a scratch.',
  off:'tripwires',cfg:{firewallChance:.02,clutchWindow:.6,sweepWarn:1.4}},
 {id:12,corp:'aurum',name:'MIDAS',rule:'midas',boss:true,cols:5,tier:3,goal:3200,unit:'damage',par:48,
  verb:'Draw the combination, then empty the vault.',detail:'While it stands open, everything turns to gold.',cfg:{firewallChance:.03,armored:0}},
 {id:13,corp:'kryos',name:'THAW',rule:'thaw',cols:5,tier:2,goal:36,unit:'blocks',par:38,
  verb:'Set lines off beside the ice.',detail:'It takes two blasts. Lines of 5 or more melt it at once.',
  off:'armour',cfg:{firewallChance:.02,armored:0,targetBase:7}},
 {id:14,corp:'kryos',name:'DRIFT',rule:'drift',cols:5,tier:2,goal:1500,unit:'damage',par:40,
  verb:'The floor slides. Catch what comes past.',detail:'A row you hold stands still.',
  off:'drift',cfg:{firewallChance:.07}},
 {id:15,corp:'kryos',name:'COLD SNAP',rule:'snap',cols:5,tier:2,goal:1500,unit:'damage',par:32,
  verb:'When it freezes, hold still.',detail:'A line that sits out a freeze counts double.',
  off:'snaps',cfg:{firewallChance:.04}},
 {id:16,corp:'kryos',name:'ZERO',rule:'zero',boss:true,cols:5,tier:3,goal:4500,unit:'damage',par:50,
  verb:'Keep hitting it. Every hit burns hotter.',detail:'Leave it alone and it cools down and heals.',cfg:{firewallChance:.04}}];

export const DEFENCES={
 unblinking:{name:'Never blinks',down:'It blinks now. Blinks take double damage.'},
 shield:{name:'Number shield',down:'The shield is gone.'},
 secondEye:{name:'Second eye',down:'One eye left.'},
 venom:{name:'Venom trail',down:'It no longer leaves firewalls behind.'},
 dark:{name:'Fights in the dark',down:'The lights stay on.'},
 brood:{name:'Calls its brood',down:'It fights alone.'},
 hidden:{name:'Hidden combination',down:'Its combination stays in view.'},
 interest:{name:'Compound interest',down:'It no longer heals behind closed doors.'},
 tripwires:{name:'Tripwires',down:'The tripwires are gone.'},
 armour:{name:'Ice armour',down:'No more ice to soak up your hits.'},
 drift:{name:'Sliding floor',down:'The floor stands still.'},
 snaps:{name:'Cold snaps',down:'It can no longer freeze you.'}};

export const job=id=>JOBS.find(j=>j.id===id);
export const bossOf=corp=>JOBS.find(j=>j.corp===corp&&j.boss);
export const jobsOf=corp=>JOBS.filter(j=>j.corp===corp&&!j.boss);
/** One star for the job, one for never being cut, one for beating par. */
export const starsFor=(j,g)=>g.phase!=='won'&&g.phase!=='breach'?0:1+(g.stats.cuts===0?1:0)+(g.clock<=j.par?1:0);

/** Three exploits to choose from after a job. */
export function rollLoot(seed,ex){const rng=new RNG(seed),pool=EXPLOIT_IDS.filter(k=>(ex[k]||0)<EXPLOITS[k].max),o=[];
 while(o.length<3&&pool.length)o.push(pool.splice(rng.int(pool.length),1)[0]);return o}

const dist=(ax,ay,bx,by)=>Math.sqrt((ax-bx)*(ax-bx)+(ay-by)*(ay-by));

export class Takedown extends Breach{
 /** `defences`: the boss defences still online. `weapon`: one stolen weapon, or null. */
 constructor(j,{seed=1,ex={},weapon=null,defences=[]}={}){
  super({seed,cfg:{...BASE,...j.cfg}});
  this.weapon=weapon;this.ex={...ex};this.ramMax+=5*this.lv('buffer');this.ram=this.ramMax;this.start(j,defences)}
 /** Puts a job on the board. RAM, exploits and weapon stay as they are, so a run can go on to the next one. */
 start(j,defences){this.job=j;this.up=new Set(defences);
  this.layer=j.tier;this.cols=j.cols;this.cool=new Array(this.cells).fill(0);this.ghosts=this.lv('ghost');
  this.coreMax=this.core=j.goal;this.focus=0;this.stasis=this.weapon==='stasis';this.healing=0;this.rule=RULES[j.rule](this)}
 get isBoss(){return !!this.job?.boss}
 // pieces that belong to the rule do not count as daemons, so the board stays equally full
 target(){return super.target()+this.nodes.filter(n=>n.fixed&&n.kind!=='firewall').length}
 piece(cell,kind,more={}){this.clear(cell);const n={id:this.nextID++,cell,kind,life:FOREVER,max:FOREVER,linked:false,shell:false,hop:FOREVER,age:0,fixed:true,...more};this.nodes.push(n);return n}
 clear(cell){const n=this.at(cell);if(!n)return;this.chain=this.chain.filter(id=>id!==n.id);this.nodes.splice(this.nodes.indexOf(n),1)}
 /** Healing builds up in whole points, so the core stays an integer. */
 mend(x){this.healing+=x;const n=Math.floor(this.healing);this.healing-=n;this.core=Math.min(this.coreMax,this.core+n)}
 /** Runs `f` while the rule's loose pieces are off the board, so no exploit or loop can eat them. */
 shelter(f){const keep=this.nodes.filter(n=>n.fixed&&!n.linked);this.nodes=this.nodes.filter(n=>!keep.includes(n));const r=f();this.nodes.push(...keep);return r}
 checkRAM(){return this.ram>0||this.phase!=='play'?[]:this.shelter(()=>super.checkRAM())}
 slowed(){return this.weapon==='overseer'&&this.holding&&this.chain.length>=5&&this.focus<.8}
 tick(dt){if(dt<=0||this.phase==='won'||this.phase==='over')return[];
  if(this.phase==='breach'){this.phaseT+=dt;if(this.phaseT<this.c.breachTime)return[];this.phase='won';return[{t:'won'}]}
  if(!this.holding)this.focus=0;
  if(this.slowed()){this.focus+=dt*.35;dt*=.35}
  const ev=super.tick(dt);if(this.phase==='play'&&this.rule.tick)ev.push(...this.rule.tick(dt),...this.checkRAM());return ev}
 enter(cell){const n=this.at(cell),own=n&&this.rule.enter?this.rule.enter(n,cell):null;return own??super.enter(cell)}
 /** One link, without asking the rule. */
 link(cell){return super.enter(cell)}
 cut(why,cell){if(!this.stasis)return super.cut(why,cell);this.stasis=false;return[{t:'stasis',cell}]}
 /** The line falls apart, but nobody caught you: no cost. */
 drop(){for(const id of this.chain)this.node(id).linked=false;this.chain=[];this.holding=false}
 resolve(circuit){const before=this.rule.before?.(circuit)??[];if(!this.chain.length){this.holding=false;return before}
  const fork=this.ex.fork,hit=this.chain.map(id=>this.node(id));
  if(this.weapon==='fang'&&hit.length>=4)this.ex.fork=(fork||0)+2;
  const gild=this.weapon==='touch'&&hit[0].kind==='daemon';if(gild){hit[0].kind='cache';this.ram=Math.min(this.ramMax,this.ram+1)}
  const left=this.core;this.core=FOREVER;const ev=this.shelter(()=>super.resolve(circuit));this.core=left;
  if(fork===undefined)delete this.ex.fork;else this.ex.fork=fork;
  const d=ev[0],r=this.rule.hit(d,hit);d.gain=Math.max(0,Math.min(this.core,Math.round(r.gain)));d.note=r.note;d.good=r.good??d.gain>0;
  this.core-=d.gain;ev.push(...(r.ev??[]));
  if(this.core<=0){this.core=0;this.phase='breach';this.phaseT=0;this.nodes=[];this.sweeps=[];ev.push({t:'breach'})}
  return[...before,...ev]}
 /** A random cell with nothing on it, or -1. */
 vacant(){const free=[];for(let i=0;i<this.cells;i++)if(!this.at(i))free.push(i);return free.length?free[this.rng.int(free.length)]:-1}
}

// ---------- shared parts ----------

/** Lights that catch a fingertip. `catchTime` is how long it may stay in one. */
export class Lights{
 constructor(g,catchTime){this.g=g;this.list=[];this.catchTime=catchTime;this.seen=0}
 add(speed,r,chase=false){const g=this.g,l={x:g.rng.unit()*g.cols,y:g.rng.unit()*g.cols,tx:0,ty:0,speed,r,chase,on:true};this.aim(l);this.list.push(l);return l}
 aim(l){const g=this.g;l.tx=.4+g.rng.unit()*(g.cols-.8);l.ty=.4+g.rng.unit()*(g.cols-.8)}
 covers(x,y){return this.list.some(l=>l.on&&dist(l.x,l.y,x,y)<l.r)}
 lit(cell){return this.covers(...this.g.center(cell))}
 tick(dt){const g=this.g,live=g.holding&&g.chain.length>0;
  for(const l of this.list){if(!l.on)continue;const chase=l.chase&&live;if(chase){l.tx=g.finger.x;l.ty=g.finger.y}
   const d=dist(l.x,l.y,l.tx,l.ty),s=l.speed*(l.chase&&!live?.55:1)*dt;if(d<=s){if(!chase)this.aim(l)}else{l.x+=(l.tx-l.x)/d*s;l.y+=(l.ty-l.y)/d*s}}
  if(live&&g.fever<=0&&this.covers(g.finger.x,g.finger.y)){this.seen+=dt/this.catchTime;if(this.seen>=1){this.seen=0;return g.cut('light',null)}}
  else this.seen=Math.max(0,this.seen-dt*2.5);
  return[]}
}

/** Bodies that crawl over the grid. They can only be taken from the tail up; touching one pins it. */
class Snakes{
 constructor(g){this.g=g;this.list=[]}
 grow(len,{step,head=false,trail=0}){const g=this.g,blocked=i=>{const n=g.at(i);return n&&(n.fixed||n.linked)};
  // a free path, found by walking; the first cell is the tail
  for(let tries=0;tries<40;tries++){const path=[g.rng.int(g.cells)];if(blocked(path[0]))continue;
   while(path.length<len+(head?1:0)){const o=g.adjacent(path[path.length-1]).filter(i=>!path.includes(i)&&!blocked(i));if(!o.length)break;path.push(o[g.rng.int(o.length)])}
   if(path.length<len+(head?1:0))continue;
   const s={ids:[],head:null,step,t:-.5,trail,moves:0,len,age:0};
   path.forEach((c,i)=>{if(head&&i===len)s.head=g.piece(c,'firewall',{head:true}).id;else s.ids.push(g.piece(c,'seg').id)});this.list.push(s);return s}
  return null}
 of(id){return this.list.find(s=>s.ids.includes(id))}
 tail(s){return s.ids.find(id=>!this.g.node(id).linked)}
 enter(n){const g=this.g;if(n.head)return g.cut('bite',n.cell);if(n.kind!=='seg'||n.linked)return null;
  return this.tail(this.of(n.id))===n.id?null:[{t:'clank',cell:n.cell}]}
 tick(dt){const g=this.g,ev=[];for(const s of this.list){s.age+=dt;const parts=[...s.ids,...(s.head?[s.head]:[])].map(id=>g.node(id));
   if(parts.some(n=>n.linked))continue;s.t+=dt;if(s.t<s.step)continue;s.t=0;
   const lead=parts[parts.length-1],o=g.adjacent(lead.cell).filter(i=>{const n=g.at(i);return !n||(!n.fixed&&!n.linked&&n.kind!=='firewall')});
   if(!o.length){if(parts.length>1){const cells=parts.map(n=>n.cell).reverse();parts.forEach((n,i)=>n.cell=cells[i])}continue}
   const to=o[g.rng.int(o.length)],left=parts[0].cell;g.clear(to);
   for(let i=0;i<parts.length-1;i++)parts[i].cell=parts[i+1].cell;lead.cell=to;s.moves++;
   if(s.trail&&s.moves%s.trail===0&&!g.at(left)){g.nodes.push({id:g.nextID++,cell:left,kind:'firewall',life:g.c.firewallLife,max:g.c.firewallLife,linked:false,shell:false,hop:9,age:0});ev.push({t:'corrupt',cell:left})}
   ev.push({t:'slither',id:s.ids[0]})}
  return ev}
 /** After a detonation: which bodies lost parts, and which are gone. */
 settle(hit){const gone=new Set(hit.filter(n=>n.kind==='seg').map(n=>n.id)),out=[];
  for(const s of this.list){const n=s.ids.filter(id=>gone.has(id)).length;if(!n)continue;s.ids=s.ids.filter(id=>!gone.has(id));out.push({s,taken:n,dead:!s.ids.length,whole:n===s.len})}
  for(const o of out)if(o.dead){const h=o.s.head&&this.g.node(o.s.head);if(h)this.g.nodes.splice(this.g.nodes.indexOf(h),1)}
  this.list=this.list.filter(s=>s.ids.length);return out}
}

/** Keys that must be drawn in the order they lit up. */
class Lock{
 constructor(g,hide){this.g=g;this.hide=hide;this.ids=[];this.t=0;this.pace=.34}
 get lit(){return this.t>=0?Math.min(this.ids.length,1+Math.floor(this.t/this.pace)):0}
 get shown(){return !this.hide||this.t<this.pace*this.ids.length+.7}
 get next(){return this.ids.filter(id=>this.g.node(id).linked).length}
 deal(len){const g=this.g;for(const id of this.ids){const n=g.node(id);if(n)g.clear(n.cell)}this.ids=[];this.t=-.35;
  for(let tries=0;tries<60;tries++){const path=[g.rng.int(g.cells)];
   while(path.length<len){const o=[];for(let i=0;i<g.cells;i++)if(g.near(path[path.length-1],i)&&!path.includes(i))o.push(i);if(!o.length)break;path.push(o[g.rng.int(o.length)])}
   if(path.length===len){this.ids=path.map(c=>g.piece(c,'key').id);return}}}
 replay(){this.t=-.2}
 enter(n){if(n.kind!=='key'||n.linked)return null;const g=this.g,at=this.next;
  if(this.ids[at]!==n.id){g.drop();g.ram-=1;this.replay();return[{t:'wrong',cell:n.cell}]}
  const ev=g.link(n.cell);return at===this.ids.length-1?[...ev,...g.resolve(false)]:ev}
 /** Letting go halfway leaves the keys where they are and shows them again. */
 before(){const g=this.g,k=this.next;if(!k||k===this.ids.length)return[];for(const id of this.ids)g.node(id).linked=false;g.chain=g.chain.filter(id=>!this.ids.includes(id));this.replay();return[{t:'wrong',cell:-1}]}
 opened(nodes){const n=nodes.filter(m=>m.kind==='key').length;if(!n)return 0;this.ids=[];return n}
 tick(dt){const a=this.lit;this.t+=dt;const b=this.lit;return b>a?[{t:'show',i:b,cell:this.g.node(this.ids[b-1]).cell}]:[]}
}

/** Traces that aim at your line, or at random when there is none. */
export class Wires{
 constructor(g,every){this.g=g;this.every=every;this.t=0}
 tick(dt){const g=this.g;if(g.fever>0)return[];this.t+=dt;if(this.t<this.every)return[];this.t=0;const axis=g.rng.int(2);
  const cell=g.chain.length?g.node(g.chain[g.rng.int(g.chain.length)]).cell:g.rng.int(g.cells);return[g.sweep(axis,axis===0?Math.floor(cell/g.cols):cell%g.cols)]}
}

/** Blocks that fill the floor and only break from a blast beside them. */
class Ice{
 constructor(g,every,limit){this.g=g;this.every=every;this.limit=limit;this.t=0}
 all(){return this.g.nodes.filter(n=>n.kind==='ice')}
 get count(){return this.all().length}
 add(){const c=this.g.vacant();if(c<0)return[];this.g.piece(c,'ice',{hp:2});return[{t:'freeze',cell:c}]}
 enter(n){return n.kind==='ice'?[]:null}
 tick(dt){const g=this.g;this.t+=dt;if(this.t<this.every)return[];this.t=0;if(this.count<this.limit)return this.add();
  const cells=this.all().map(n=>n.cell);g.nodes=g.nodes.filter(n=>n.kind!=='ice');g.ram-=6;return[...(g.chain.length?g.cut('overrun',null):[]),{t:'overrun',cells}]}
 blast(d){const g=this.g,ev=[];let gone=0,hurt=0;for(const n of this.all())if(d.cells.some(c=>g.near(c,n.cell))){n.hp-=d.n>=5?2:1;if(n.hp<=0){gone++;g.clear(n.cell);ev.push({t:'melt',cell:n.cell})}else{hurt++;ev.push({t:'chip',cell:n.cell})}}return{gone,hurt,ev}}
}

/** Rows that slide one cell at a time, neighbours in opposite directions. A held row stays put. */
export class Floor{
 constructor(g,every){this.g=g;this.every=every;this.t=0;this.dir=g.rng.int(2)}
 way(row){return(row+this.dir)%2===0?1:-1}
 tick(dt){const g=this.g,n=g.cols;this.t+=dt;if(this.t<this.every)return[];this.t=0;const held=new Set(g.chain.map(id=>Math.floor(g.node(id).cell/n)));
  for(const m of g.nodes){const row=Math.floor(m.cell/n);if(!held.has(row))m.cell=row*n+(m.cell%n+this.way(row)+n)%n}
  return[{t:'drift'}]}
}

/** Freezes that punish any movement of a held line. */
export class Cold{
 constructor(g,every){this.g=g;this.every=every;this.t=0;this.state='calm';this.from=null;this.mult=1}
 take(){const m=this.mult;this.mult=1;return m}
 tick(dt){const g=this.g,live=g.holding&&g.chain.length>0;this.t+=dt;if(!live){this.mult=1;this.from=null}
  if(this.state==='calm'){if(this.t<this.every)return[];this.t=0;this.state='warn';return[{t:'chill'}]}
  if(this.state==='warn'){if(this.t<1)return[];this.t=0;this.state='frozen';this.from=live?{...g.finger}:null;return[{t:'snap'}]}
  for(const n of g.nodes)if(!n.fixed)n.life+=dt; // nothing ages while it is frozen
  if(live&&!this.from)this.from={...g.finger};
  if(live&&dist(this.from.x,this.from.y,g.finger.x,g.finger.y)>.35){this.from={...g.finger};return g.cut('cold',null)}
  if(this.t<1.2)return[];this.t=0;this.state='calm';if(live)this.mult=Math.min(4,this.mult*2);return[{t:'release',held:live}]}
}

// ---------- one rule per job ----------
// hit(d,nodes) turns a detonation into progress: {gain, note, good, ev}.
const RULES={
 courier(g){const n=g.cols,last=n-1;
  const place=()=>{for(const m of g.nodes.filter(m=>m.fixed))g.clear(m.cell);const side=g.rng.int(4),a=g.rng.int(n),b=g.rng.int(n);
   const [s,d]=[[a*n,b*n+last],[a*n+last,b*n],[a,last*n+b],[last*n+a,b]][side];g.piece(s,'src');g.piece(d,'dst')};
  place();let deliver=false;const carrying=()=>g.chain.length>0&&g.node(g.chain[0]).kind==='src';
  return{carrying,
   enter(m){if(m.kind==='src')return g.chain.length?[]:null;if(m.kind!=='dst')return null;if(!carrying())return[];deliver=true;const ev=g.resolve(false);deliver=false;return ev},
   // letting go too early: the packet jumps back, the daemons still count for RAM
   before(){if(!carrying()||deliver)return[];const s=g.node(g.chain.shift());s.linked=false;return[{t:'drop',cell:s.cell}]},
   hit(d){if(!deliver)return{gain:0,note:'NO PACKET',good:false};place();return{gain:d.n,note:'DELIVERED +'+d.n,ev:[{t:'deliver',n:d.n}]}}}},

 tumbler(g){const seq=[];const wave=[3,4,3,5,4,6,5,6];for(let i=0;i<g.job.goal;i++)seq.push(wave[i%wave.length]+(g.rng.unit()<.25?1:0));let i=0;
  return{seq,get want(){return seq[i]},get done(){return i},
   hit(d){const ok=d.circuit||d.n===seq[i];if(!ok)return{gain:0,note:d.n<seq[i]?'TOO SHORT':'TOO LONG',good:false,ev:[{t:'jam'}]};i++;return{gain:1,note:'CLICK',ev:[{t:'click',i}]}}}},

 lights(g){const L=new Lights(g,.38);L.add(1.5,.95);L.add(1.9,.8);
  return{lights:L,lit:c=>L.lit(c),tick:dt=>L.tick(dt),
   hit(d){const lit=d.cells.filter(c=>L.lit(c)).length;return{gain:d.dmg*(1+lit/d.n),note:lit?lit+' IN THE LIGHT':''}}}},

 dark(g){let t=1.2;const every=3.4;
  return{dark:true,get ping(){return t},tick(dt){t+=dt;if(t<every)return[];t=0;return[{t:'ping'}]},hit:d=>({gain:d.dmg})}},

 infection(g){let t=0;const every=1.15,limit=12;
  const all=()=>g.nodes.filter(n=>n.kind==='firewall');
  const infect=cell=>{g.nodes.push({id:g.nextID++,cell,kind:'firewall',life:FOREVER,max:FOREVER,linked:false,shell:false,hop:9,age:0})};
  for(let i=0;i<3;i++){const c=g.rng.int(g.cells);if(!g.at(c))infect(c)}
  return{limit,get count(){return all().length},
   tick(dt){const ev=[];for(const n of all())n.life=n.max=FOREVER;t+=dt;
    if(t>=every){t=0;const from=all(),pool=[...new Set((from.length?from.flatMap(n=>g.adjacent(n.cell)):[...Array(g.cells).keys()]).filter(c=>!g.at(c)))];
     if(pool.length){const c=pool[g.rng.int(pool.length)];infect(c);ev.push({t:'corrupt',cell:c})}}
    if(all().length>=limit){const cells=all().map(n=>n.cell);g.nodes=g.nodes.filter(n=>n.kind!=='firewall');g.ram-=6;ev.push(...(g.chain.length?g.cut('overrun',null):[]),{t:'overrun',cells})}
    return ev},
   hit(d){const n=d.burned.length;return d.circuit?{gain:n,note:n?n+' BURNED':'NOTHING TO BURN',good:n>0}:{gain:0,note:'CLOSE THE LOOP',good:false}}}},

 brood(g){const S=new Snakes(g);let t=0;const add=()=>S.grow(3+g.rng.int(3),{step:.7});add();
  return{snakes:S,enter:n=>S.enter(n),
   tick(dt){t+=dt;if(S.list.length<2&&t>1.1){t=0;const s=add();if(s)return[...S.tick(dt),{t:'hatch',cell:g.node(s.ids[0]).cell}]}return S.tick(dt)},
   hit(d,nodes){const r=S.settle(nodes);let gain=0,whole=false;for(const o of r){gain+=o.taken*(o.whole?2:1);whole||=o.whole}return{gain,note:whole?'WHOLE BODY ×2':r.length?'':'NO TAIL',good:gain>0}}}},

 argus(g){const L=new Lights(g,.62),eye=L.add(1.7,.85,true),up=g.up;let blink=0,shut=0,st=0,stage=0;
  if(up.has('secondEye'))L.add(1.7,.8);
  const roll=()=>3+g.rng.int(3);const shield={on:up.has('shield'),want:roll(),t:0};
  return{lights:L,eye,shield,lit:c=>L.lit(c),get want(){return shield.on?shield.want:0},get shut(){return shut},get stage(){return stage},
   tick(dt){const ev=[];
    if(shut>0){shut-=dt;if(shut<=0){shut=0;eye.on=true;ev.push({t:'open'})}}
    else if(!up.has('unblinking')){blink+=dt;if(blink>=6){blink=0;shut=2.4;eye.on=false;ev.push({t:'blink'})}}
    if(!shield.on&&up.has('shield')){shield.t-=dt;if(shield.t<=0){shield.on=true;shield.want=roll();ev.push({t:'shieldUp'})}}
    if(stage>0&&g.fever<=0){st+=dt;const every=stage===1?5:3.8;if(st>=every){st=0;const f=g.finger&&g.holding?g.finger:{x:g.rng.unit()*g.cols,y:g.rng.unit()*g.cols},k=v=>Math.max(0,Math.min(g.cols-1,Math.floor(v))),axis=g.rng.int(2);
      ev.push(g.sweep(axis,k(axis?f.x:f.y)));if(stage===2)ev.push(g.sweep(1-axis,k(axis?f.y:f.x)))}}
    return[...ev,...L.tick(dt)]},
   hit(d){if(shield.on){if(!d.circuit&&d.n!==shield.want)return{gain:0,note:'SHIELDED',good:false,ev:[{t:'jam'}]};shield.on=false;shield.t=9;return{gain:d.dmg,note:'',ev:[{t:'shieldDown'}]}}
    const gain=d.dmg*(shut>0?2:1),left=g.core-gain,next=left<g.coreMax*.33?2:left<g.coreMax*.66?1:0,ev=[];
    if(next>stage&&left>0){stage=next;eye.speed=1.7+.35*stage;g.ram=Math.min(g.ramMax,g.ram+4);ev.push({t:'stage',stage})}
    return{gain,note:shut>0?'BLIND HIT ×2':'',ev}}}},

 hydra(g){const S=new Snakes(g),up=g.up;let round=0,open=0,call=0;
  const rise=()=>{open=0;const k=round+1,s=S.grow(Math.min(8,4+k),{step:Math.max(.42,.72-.07*k),head:true,trail:up.has('venom')?3:0});if(s)round=k;return s};let main=rise(),ping=1.2;
  return{snakes:S,dark:up.has('dark'),get ping(){return ping},get open(){return open},get round(){return round},enter:n=>S.enter(n),
   tick(dt){const ev=[];ping+=dt;if(ping>=3.4){ping=0;if(up.has('dark'))ev.push({t:'ping'})}
    if(open>0){open-=dt;if(open<=0){open=0;main=rise();if(main)ev.push({t:'rise',round})}}else if(!main){main=rise();if(main)ev.push({t:'rise',round})}
    else if(up.has('brood')){call+=dt;if(call>=6&&S.list.length<2){call=0;const s=S.grow(2,{step:.8});if(s)ev.push({t:'hatch',cell:g.node(s.ids[0]).cell})}
     // a hatchling left alone feeds the body
     const kid=S.list.find(s=>s!==main&&s.age>7);if(kid&&!kid.ids.some(id=>g.node(id).linked)){for(const id of kid.ids)g.clear(g.node(id).cell);S.list=S.list.filter(s=>s!==kid);g.mend(g.coreMax*.05);ev.push({t:'heal'})}}
    return[...ev,...S.tick(dt)]},
   hit(d,nodes){const r=S.settle(nodes),cut=r.find(o=>o.s===main);
    if(cut?.dead){main=null;open=7;return{gain:d.dmg,note:'',ev:[{t:'expose',round}]}}
    if(open>0)return{gain:d.dmg*2,note:'HEART HIT ×2'};
    return{gain:0,note:r.length?'-'+r.reduce((a,o)=>a+o.taken,0)+' SEGMENTS':'ARMOURED',good:r.length>0}}}},

 pattern(g){const wave=[3,3,4,4,5,5,6];let i=0;const K=new Lock(g,true);K.deal(wave[0]);
  return{lock:K,enter:n=>K.enter(n),before:()=>K.before(),tick:dt=>K.tick(dt),
   hit(d,nodes){const n=K.opened(nodes);if(!n)return{gain:0,note:'',good:false};i++;g.ram=Math.min(g.ramMax,g.ram+2);K.deal(wave[Math.min(i,wave.length-1)]);return{gain:n,note:'OPEN +'+n,ev:[{t:'click',i}]}}}},

 interest(g){let t=.5;const top=8,step=.55;const bars=()=>g.nodes.filter(n=>n.kind==='bar');
  return{top,tick(dt){const ev=[];t+=dt;
    for(const b of bars()){if(b.linked)continue;b.t+=dt;b.v=Math.min(top,1+Math.floor(b.t/step));if(b.t>=step*(top+1)){g.clear(b.cell);ev.push({t:'fade',cell:b.cell,kind:'bar'})}}
    if(t>=.75&&bars().length<6){t=0;const c=g.vacant();if(c>=0){g.piece(c,'bar',{v:1,t:0});ev.push({t:'spawn',cell:c,kind:'bar'})}}return ev},
   hit(d,nodes){const b=nodes.filter(n=>n.kind==='bar'),sum=b.reduce((a,n)=>a+n.v,0),two=b.length>=3?2:1;return{gain:sum*two,note:sum?'+'+sum*two+' GOLD':'NO GOLD',good:sum>0}}}},

 tripwire(g){const W=new Wires(g,2.1);return{tick:dt=>W.tick(dt),hit:d=>d.clutch?(g.ram=Math.min(g.ramMax,g.ram+1),{gain:d.dmg*1.6,note:'JUST IN TIME'}):{gain:d.dmg*.2,note:'TOO SAFE',good:false}}},

 midas(g){const up=g.up,K=new Lock(g,up.has('hidden')),W=new Wires(g,4.2),usual=g.c.cache;let open=0,stage=0;K.deal(4);
  return{lock:K,get open(){return open},get stage(){return stage},enter:n=>K.enter(n),before:()=>K.before(),
   tick(dt){const ev=[];
    if(open>0){open-=dt;if(open<=0){open=0;g.c.cache=usual;K.deal(4+stage);ev.push({t:'shut'})}}
    else{ev.push(...K.tick(dt));if(up.has('interest'))g.mend(g.coreMax*.006*dt)}
    if(up.has('tripwires'))ev.push(...W.tick(dt));return ev},
   hit(d,nodes){if(K.opened(nodes)){open=7.5;g.c.cache=.45;for(const n of g.nodes)if(n.kind==='daemon'&&!n.linked)n.kind='cache';return{gain:d.dmg,note:'',ev:[{t:'vault'}]}}
    if(open<=0)return{gain:0,note:'LOCKED',good:false};
    const left=g.core-d.dmg,next=left<g.coreMax*.33?2:left<g.coreMax*.66?1:0,ev=[];if(next>stage&&left>0){stage=next;g.ram=Math.min(g.ramMax,g.ram+4);ev.push({t:'stage',stage})}
    return{gain:d.dmg,note:'',ev}}}},

 thaw(g){const I=new Ice(g,.95,13);I.add();I.add();I.add();return{ice:I,enter:n=>I.enter(n),tick:dt=>I.tick(dt),
   hit(d){const r=I.blast(d);return{gain:r.gone,note:r.gone?r.gone+' MELTED':r.hurt?'CRACKED':'NO ICE NEAR',good:r.gone+r.hurt>0,ev:r.ev}}}},

 drift(g){const F=new Floor(g,1.15);return{floor:F,tick:dt=>F.tick(dt),hit:d=>({gain:d.dmg})}},

 snap(g){const C=new Cold(g,3.4);return{cold:C,tick:dt=>C.tick(dt),hit(d){const m=C.take();return{gain:d.dmg*m,note:m>1?'FROZEN SOLID \u00d7'+m:''}}}},

 zero(g){const up=g.up,I=new Ice(g,2.1,9),F=new Floor(g,2.2),C=new Cold(g,6),W=new Wires(g,4.6);let heat=0,t=0,stage=0;const hold=()=>4.6-.5*stage;
  return{ice:up.has('armour')?I:null,floor:up.has('drift')?F:null,cold:up.has('snaps')?C:null,get heat(){return heat},get warm(){return heat?1-t/hold():0},get stage(){return stage},get power(){return 1+.5*heat},
   enter:n=>I.enter(n),
   tick(dt){const ev=[];t+=dt;if(heat>0&&t>=hold()){t=0;heat--;ev.push({t:'cool',heat})}
    if(!heat&&t>2)g.mend(g.coreMax*.008*dt);
    if(up.has('armour'))ev.push(...I.tick(dt));if(up.has('drift'))ev.push(...F.tick(dt));if(up.has('snaps'))ev.push(...C.tick(dt));if(stage>0)ev.push(...W.tick(dt));return ev},
   hit(d){const r=up.has('armour')?I.blast(d):{ev:[]},soak=Math.max(.4,1-.1*I.count),m=C.take(),gain=d.dmg*(1+.5*heat)*soak*m,left=g.core-gain,next=left<g.coreMax*.33?2:left<g.coreMax*.66?1:0,ev=[...r.ev];
    if(d.n>=3){heat=Math.min(4,heat+1);t=0;ev.push({t:'burn',heat})}
    if(next>stage&&left>0){stage=next;g.ram=Math.min(g.ramMax,g.ram+4);ev.push({t:'stage',stage})}
    return{gain,note:soak<1?'ICE SOAKS '+Math.round(100-soak*100)+'%':m>1?'FROZEN SOLID \u00d7'+m:'',ev}}}}
};
