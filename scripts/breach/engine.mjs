// BREACH engine: deterministic reference. The Swift BreachEngine mirrors this 1:1.
const M=(1n<<64n)-1n;
export class RNG{constructor(s){this.s=BigInt(s)&M}
 next(){this.s=(this.s+0x9E3779B97F4A7C15n)&M;let z=this.s;z=((z^(z>>30n))*0xBF58476D1CE4E5B9n)&M;z=((z^(z>>27n))*0x94D049BB133111EBn)&M;return z^(z>>31n)}
 unit(){return Number(this.next()>>11n)*1.1102230246251565e-16}
 int(n){return Math.min(n-1,Math.floor(this.unit()*n))}}

// integer power and distance spelled out, so JS and Swift agree to the last bit
const pw=(b,n)=>{let r=1;for(let i=0;i<n;i++)r*=b;return r},len=(x,y)=>Math.sqrt(x*x+y*y);

export const EXPLOITS={
 fork:{max:3},amp:{max:3},ghost:{max:3},cold:{max:3},leech:{max:3},circuit:{max:2},
 buffer:{max:3},honeypot:{max:2},reboot:{max:1},surge:{max:3},primer:{max:2},burner:{max:1}};
export const EXPLOIT_IDS=Object.keys(EXPLOITS);

export const CFG={
 ramBase:20,drain:1,drainPerLayer:.07,drainAccel:.008,holdDrain:.5,
 refillLink:.42,refillSolo:.25,refillLong:.22,refillLayer:12,cutCost:3,
 baseLife:3.6,lifeDecay:.93,minLife:1.7,firewallLife:3.4,
 spawn:.50,spawnDecay:.94,minSpawn:.24,targetBase:5,targetPerLayer:.55,
 firewallChance:.05,firewallPerLayer:.012,firewallMax:.15,
 cache:.05,armored:.16,armoredFrom:2,worm:.10,wormFrom:3,wormHop:.8,cooldown:.32,
 pts:{daemon:10,armored:25,cache:40,worm:20},
 multPerLink:.5,coreBase:480,coreGrowth:1.34,bossFactor:1.35,bossEvery:4,
 heatPerLink:.034,feverTime:6,feverMult:1.5,circuitMin:4,circuitMult:1.5,
 sweepFrom:3,sweepEvery:7,sweepBoss:3.4,sweepWarn:1.25,sweepLive:.28,
 gridGrowLayer:6,linkRadius:.47,wallRadius:.31,breachTime:1.5,
 clutchWindow:.4,clutchMult:1.5,carryMax:.2};

export class Breach{
 constructor({seed=1,ramBonus=0,linkBonus=0,ghosts=0,feverBonus=0,start=null,cfg=CFG}={}){
  this.c=cfg;this.rng=new RNG(seed);this.feverBonus=feverBonus;this.linkBonus=linkBonus;this.deckGhosts=ghosts;
  this.ramMax=cfg.ramBase+ramBonus;this.ram=this.ramMax;this.ex={};this.score=0;this.layer=0;this.clock=0;
  this.nextID=1;this.heat=0;this.fever=0;this.phase='play';this.draft=[];this.phaseT=0;this.rebootUsed=false;
  this.stats={bestChain:0,links:0,circuits:0,fevers:0,cuts:0,clutches:0};this.carry=0;this.best=0;if(start&&!(start==='surge'&&!this.c.heatPerLink))this.install(start);this.enterLayer()}
 lv(k){return this.ex[k]||0}
 get isBoss(){return this.layer%this.c.bossEvery===0}
 get cells(){return this.cols*this.cols}
 enterLayer(){const c=this.c;this.layer++;this.cols=this.layer>=c.gridGrowLayer?5:4;
  this.coreMax=Math.round(c.coreBase*pw(c.coreGrowth,this.layer-1)*(this.isBoss?c.bossFactor:1));this.core=this.coreMax-Math.min(this.carry,Math.floor(this.coreMax*c.carryMax));this.carry=0;
  this.nodes=[];this.cool=new Array(this.cells).fill(0);this.chain=[];this.holding=false;this.finger=null;this.sweeps=[];
  this.spawnT=0;this.sweepT=0;this.ghosts=this.lv('ghost');this.phase='play';this.phaseT=0}
 life(){return Math.max(this.c.minLife,this.c.baseLife*pw(this.c.lifeDecay,this.layer-1))}
 drainFactor(){const l=this.layer-1;return 1+this.c.drainPerLayer*l+this.c.drainAccel*l*l}
 spawnInterval(){const s=Math.max(this.c.minSpawn,this.c.spawn*pw(this.c.spawnDecay,this.layer-1));return this.fever>0?Math.min(s,.2):s}
 target(){const t=Math.floor(this.c.targetBase+this.c.targetPerLayer*(this.layer-1));return Math.min(Math.floor(this.cells*.62),this.fever>0?t+3:t)}
 get mult(){return this.multFor(this.chain.length)}
 multFor(n){return 1+(this.c.multPerLink+.12*this.lv('amp'))*Math.max(0,n-1+this.lv('primer'))}
 circuitMin(){return Math.max(3,this.c.circuitMin-(this.lv('circuit')>0?1:0))}
 node(id){return this.nodes.find(n=>n.id===id)}
 at(cell){return this.nodes.find(n=>n.cell===cell)}
 spawn(){const free=[];for(let i=0;i<this.cells;i++)if(this.cool[i]<=0&&!this.at(i))free.push(i);
  if(!free.length)return null;const cell=free[this.rng.int(free.length)],r=this.rng.unit(),c=this.c;let kind='daemon';
  if(this.fever<=0){const fw=Math.min(c.firewallMax,c.firewallChance+c.firewallPerLayer*(this.layer-1)),ca=c.cache*(1+this.lv('honeypot'));
   const ar=this.layer>=c.armoredFrom?c.armored:0,wo=this.layer>=c.wormFrom?c.worm:0;
   if(r<fw)kind='firewall';else if(r<fw+ca)kind='cache';else if(r<fw+ca+ar)kind='armored';else if(r<fw+ca+ar+wo)kind='worm'}
  const L=kind==='firewall'?c.firewallLife:this.life()*(kind==='cache'?.75:kind==='armored'?1.25:1);
  const n={id:this.nextID++,cell,kind,life:L,max:L,linked:false,shell:kind==='armored',hop:c.wormHop,age:0};this.nodes.push(n);return n}
 tick(dt){const ev=[];if(dt<=0||this.phase==='over'||this.phase==='draft')return ev;const c=this.c;
  if(this.phase==='breach'){this.phaseT+=dt;if(this.phaseT>=c.breachTime){this.phase='draft';this.draft=this.rollDraft();ev.push({t:'draft'})}return ev}
  this.clock+=dt;
  const w=this.holding&&this.chain.length?dt*(1-.22*this.lv('cold')):dt;
  if(this.fever>0){this.fever-=dt;if(this.fever<=0){this.fever=0;this.heat=0;ev.push({t:'feverEnd'})}}
  const hold=this.holding&&this.chain.length>0?c.holdDrain:0;
  this.ram-=dt*(c.drain*this.drainFactor()+hold)*(this.fever>0?.5:1);
  for(let i=0;i<this.cells;i++)if(this.cool[i]>0)this.cool[i]-=w;
  // decay: a neglected daemon corrupts into a firewall
  for(const n of [...this.nodes]){n.age+=dt;if(n.linked)continue;n.life-=w;
   if(n.life<=0){if(n.kind==='daemon'||n.kind==='armored'||n.kind==='worm'){
     if(this.fever>0){n.life=.5;continue}
     n.kind='firewall';n.shell=false;n.life=n.max=c.firewallLife;n.age=0;ev.push({t:'corrupt',cell:n.cell})}
    else{this.nodes.splice(this.nodes.indexOf(n),1);ev.push({t:'fade',cell:n.cell,kind:n.kind})}continue}
   if(n.kind==='worm'){n.hop-=w;if(n.hop<=0){n.hop=c.wormHop;const o=this.adjacent(n.cell).filter(i=>!this.at(i)&&this.cool[i]<=0);
     if(o.length){const from=n.cell;n.cell=o[this.rng.int(o.length)];ev.push({t:'hop',id:n.id,from,cell:n.cell})}}}}
  // a wall that formed or a worm that moved under a resting finger never cuts: only entering a cell does
  this.spawnT+=w;const iv=this.spawnInterval();let live=this.nodes.filter(n=>n.kind!=='firewall').length;
  while(this.spawnT>=iv&&live<this.target()){const n=this.spawn();if(!n)break;this.spawnT-=iv;live++;ev.push({t:'spawn',cell:n.cell,kind:n.kind})}
  this.spawnT=Math.min(this.spawnT,iv);
  // trace sweeps
  if((this.layer>=c.sweepFrom)&&this.fever<=0){this.sweepT+=w;const every=this.isBoss?c.sweepBoss:Math.max(4.5,c.sweepEvery-.25*(this.layer-c.sweepFrom));
   if(this.sweepT>=every){this.sweepT=0;const axis=this.rng.int(2),index=this.rng.int(this.cols);this.sweeps.push({axis,index,t:0,fired:false});ev.push({t:'sweepWarn',axis,index})}}
  for(const s of this.sweeps){s.t+=w;if(!s.fired&&s.t>=c.sweepWarn){s.fired=true;ev.push({t:'sweepFire',axis:s.axis,index:s.index});
    if(this.holding&&this.chain.length&&this.chain.some(id=>this.onLine(this.node(id).cell,s)))ev.push(...this.cut('sweep',null))}}
  this.sweeps=this.sweeps.filter(s=>s.t<c.sweepWarn+c.sweepLive);
  ev.push(...this.checkRAM());return ev}
 onLine(cell,s){return(s.axis===0?Math.floor(cell/this.cols):cell%this.cols)===s.index}
 adjacent(i){const n=this.cols,r=Math.floor(i/n),c=i%n,o=[];if(r>0)o.push(i-n);if(r<n-1)o.push(i+n);if(c>0)o.push(i-1);if(c<n-1)o.push(i+1);return o}
 near(a,b){const n=this.cols;return Math.abs(Math.floor(a/n)-Math.floor(b/n))<=1&&Math.abs(a%n-b%n)<=1&&a!==b}
 checkRAM(){if(this.ram>0||this.phase!=='play')return[];
  if(this.lv('reboot')>0&&!this.rebootUsed){this.rebootUsed=true;this.ram=Math.min(this.ramMax,10);this.nodes=this.nodes.filter(n=>n.kind!=='firewall');return[{t:'reboot'}]}
  this.ram=0;this.phase='over';this.holding=false;this.chain=[];return[{t:'over'}]}
 // Input in grid units (0..cols). A press takes the whole cell; a drag needs to pass near the centre.
 press(x,y){if(this.phase!=='play')return[];this.holding=true;this.chain=[];this.finger={x,y};
  const col=Math.floor(x),row=Math.floor(y);if(col<0||row<0||col>=this.cols||row>=this.cols){this.inside=-1;return[]}
  this.inside=row*this.cols+col;return this.enter(this.inside)}
 move(x,y){if(!this.holding||this.phase!=='play')return[];const ev=[],a=this.finger,d=len(x-a.x,y-a.y),k=Math.max(1,Math.ceil(d/.12));
  for(let i=1;i<=k&&this.holding;i++){const px=a.x+(x-a.x)*i/k,py=a.y+(y-a.y)*i/k,col=Math.floor(px),row=Math.floor(py);
   if(col<0||row<0||col>=this.cols||row>=this.cols){this.inside=-1;continue}
   const cell=row*this.cols+col;if(cell===this.inside)continue;
   const dist=len(px-col-.5,py-row-.5),n=this.at(cell),R=n&&n.kind==='firewall'?this.c.wallRadius:this.c.linkRadius;
   if(dist<=R){this.inside=cell;ev.push(...this.enter(cell))}else if(this.inside>=0){const ic=this.inside%this.cols,ir=Math.floor(this.inside/this.cols);if(len(px-ic-.5,py-ir-.5)>.62)this.inside=-1}}
  this.finger={x,y};return ev}
 enter(cell){const n=this.at(cell);if(!n)return[];
  if(n.kind==='firewall'){if(this.ghosts+this.deckGhosts>0){if(this.ghosts>0)this.ghosts--;else this.deckGhosts--;this.nodes.splice(this.nodes.indexOf(n),1);this.cool[cell]=this.c.cooldown;return[{t:'ghost',cell}]}
   this.nodes.splice(this.nodes.indexOf(n),1);this.cool[cell]=this.c.cooldown;return this.cut('wall',cell)}
  if(n.linked){if(n.id===this.chain[0]&&this.chain.length>=this.circuitMin())return this.resolve(true);return[]}
  if(n.shell&&this.chain.length<2){n.shell=false;n.life=Math.max(n.life,1.2);return[{t:'crack',cell}]}
  n.shell=false;n.linked=true;this.chain.push(n.id);return[{t:'link',cell,kind:n.kind,n:this.chain.length}]}
 cut(why,cell){const cells=this.chain.map(id=>this.node(id).cell);for(const id of this.chain){const n=this.node(id);n.linked=false;n.life=Math.max(n.life,.8)}
  this.chain=[];this.holding=false;this.ram-=this.c.cutCost;this.heat=this.fever>0?this.heat:this.heat*.5;this.stats.cuts++;
  return[{t:'cut',why,cell,cells},...this.checkRAM()]}
 release(){if(this.phase!=='play'||!this.holding)return[];if(!this.chain.length){this.holding=false;return[]}return this.resolve(false)}
 resolve(circuit){const c=this.c,ev=[],hit=this.chain.map(id=>this.node(id)),n=hit.length;let arcs=[];
  if(this.lv('fork')>0){const cand=this.nodes.filter(m=>!m.linked&&m.kind!=='firewall'&&hit.some(h=>this.near(h.cell,m.cell)));arcs=cand.slice(0,this.lv('fork'))}
  let burned=[];if(circuit)burned=this.nodes.filter(m=>m.kind==='firewall');
  else if(this.lv('burner')>0&&n>=5)burned=this.nodes.filter(m=>m.kind==='firewall'&&hit.some(h=>this.near(h.cell,m.cell)));
  let sum=0;for(const h of [...hit,...arcs])sum+=c.pts[h.kind];sum+=burned.length*10;
  // letting go in the last instant before a trace hits your line pays extra
  const clutch=this.sweeps.some(s=>!s.fired&&s.t>=c.sweepWarn-c.clutchWindow&&hit.some(h=>this.onLine(h.cell,s)));
  const mult=this.multFor(n)*(this.fever>0?c.feverMult:1)*(circuit?c.circuitMult+.5*this.lv('circuit'):1)*(clutch?c.clutchMult:1)*this.twistBonus(hit);
  const dmg=Math.round(sum*mult);this.score+=dmg;this.core-=dmg;
  const refill=(n>1?c.refillLink:c.refillSolo)*n+(this.linkBonus+.13*this.lv('leech'))*n+c.refillLong*Math.max(0,n-2);this.ram=Math.min(this.ramMax,this.ram+refill);
  const gone=new Set([...hit,...arcs,...burned].map(m=>m.id));for(const m of this.nodes)if(gone.has(m.id))this.cool[m.cell]=c.cooldown+.05*n;
  this.nodes=this.nodes.filter(m=>!gone.has(m.id));this.chain=[];this.holding=false;
  const S=this.stats;S.bestChain=Math.max(S.bestChain,n);S.links+=n;if(circuit)S.circuits++;if(clutch)S.clutches++;
  ev.push({t:'detonate',cells:hit.map(h=>h.cell),kinds:hit.map(h=>h.kind),arcs:arcs.map(h=>h.cell),burned:burned.map(h=>h.cell),n,dmg,mult,circuit,clutch,refill});
  if(this.core<=0){this.carry=-this.core;this.core=0;const bonus=this.layer*50;this.score+=bonus;this.ram=Math.min(this.ramMax,this.ram+c.refillLayer);this.phase='breach';this.phaseT=0;this.nodes=[];this.sweeps=[];
   ev.push({t:'breach',layer:this.layer,bonus,carry:this.carry});return ev}
  if(this.fever<=0&&n>=3){this.heat+=c.heatPerLink*n*(1+.35*this.lv('surge'));
   if(this.heat>=1){this.heat=1;this.fever=c.feverTime+this.feverBonus;S.fevers++;this.sweeps=[];
    for(const m of this.nodes)if(m.kind==='firewall'){m.kind='daemon';m.life=m.max=this.life()}ev.push({t:'fever'})}}
  return ev}
 center(cell){return[cell%this.cols+.5,Math.floor(cell/this.cols)+.5]}
 sweep(axis,index){this.sweeps.push({axis,index,t:0,fired:false});return{t:'sweepWarn',axis,index}}
 /** The daily rule may make a line worth more (daily.mjs). */
 twistBonus(){return 1}
 rollDraft(){const pool=EXPLOIT_IDS.filter(k=>this.lv(k)<EXPLOITS[k].max&&!(k==='reboot'&&this.rebootUsed)&&!(k==='surge'&&!this.c.heatPerLink)),o=[];while(o.length<3&&pool.length)o.push(pool.splice(this.rng.int(pool.length),1)[0]);return o}
 install(k){this.ex[k]=this.lv(k)+1;if(k==='buffer'){this.ramMax+=5;this.ram=Math.min(this.ramMax,this.ram+5)}}
 pick(i){if(this.phase!=='draft')return[];const k=this.draft[i];if(!k&&this.draft.length)return[];if(k)this.install(k);
  this.draft=[];this.enterLayer();return[{t:'layer',layer:this.layer,picked:k}]}
}
