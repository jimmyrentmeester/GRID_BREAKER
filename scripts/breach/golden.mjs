// Records bot runs (inputs + checkpoints) for scripts/enginecheck/breach.swift
import {Breach} from './engine.mjs';import {play,P} from './sim.mjs';import {writeFileSync} from 'fs';
const runs=[];let cur=null;const PT=Breach.prototype;const o={};for(const k of['tick','press','move','release','pick'])o[k]=PT[k];
let depth=0,ops=0;const log=(g,a)=>{cur.ops.push(a);if(++ops%50===0)cur.checks.push([cur.ops.length,g.score,g.layer,g.core,g.nodes.length,g.chain.length,g.ram,g.heat,g.stats.cuts])};
PT.tick=function(dt){const r=o.tick.call(this,dt);const l=cur.ops.at(-1);if(l&&l[0]===0&&cur.checks.at(-1)?.[0]!==cur.ops.length)l[1]++;else log(this,[0,1]);return r};
const q=v=>Math.round(v*1000)/1000;
PT.press=function(x,y){x=q(x);y=q(y);const r=o.press.call(this,x,y);log(this,[1,x,y]);return r};
PT.move=function(x,y){x=q(x);y=q(y);const r=o.move.call(this,x,y);log(this,[2,x,y]);return r};
PT.release=function(){const r=o.release.call(this);log(this,[3]);return r};
PT.pick=function(i){const r=o.pick.call(this,i);log(this,[4,i]);return r};
for(const [seed,k,deck,cap] of[[11,'good',{},45],[5,'strong',{ramBonus:12,linkBonus:.15,ghosts:3,feverBonus:3},100],[7,'casual',{ghosts:1},900]]){
 cur={seed,deck:{ramBonus:0,linkBonus:0,ghosts:0,feverBonus:0,...deck},ops:[],checks:[]};ops=0;const res=play(seed,P[k],deck,cap);cur.final={score:res.score,layer:res.layer,clock:res.t,bestChain:res.best,circuits:res.circ,fevers:res.fev,cuts:res.cuts,clutches:res.clutch};runs.push(cur);console.log(k,res.score,res.layer,cur.ops.length,cur.checks.length)}
writeFileSync(process.argv[2],JSON.stringify({dt:1/60,runs}));
