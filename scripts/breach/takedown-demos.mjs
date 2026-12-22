// Finds the short games that the briefings play as an example, and writes them down:
//   node scripts/breach/takedown-demos.mjs App/GRID_BREAKER/takedown_demos.json
// A demo is a seed and the strokes of a finger as [tick, x, y] corners with straight lines
// between them. Swift plays the same strokes on the same engine (Core/Models/TakedownDemo.swift).
import {Takedown,JOBS} from './takedown.mjs';import {pilot} from './takedown-sim.mjs';import {writeFileSync} from 'fs';
const HAND={react:.5,think:.14,speed:4.6,goal:4,err:0,patient:true},SECONDS=15,SEEDS=+process.argv[3]||400;
const q=v=>Math.round(v*1000)/1000;

/** Moves with a steady speed become one straight piece. */
function corners(points){const out=[points[0]];let from=0;
 const straight=(a,z)=>{for(let i=a+1;i<z;i++){const f=(points[i][0]-points[a][0])/(points[z][0]-points[a][0]);
  for(const k of [1,2])if(Math.abs(points[a][k]+(points[z][k]-points[a][k])*f-points[i][k])>.03)return false}return true};
 for(let i=2;i<points.length;i++)if(!straight(from,i)){from=i-1;out.push(points[from])}
 if(points.length>1)out.push(points.at(-1));return out}

function record(j,seed){const g=new Takedown(j,{seed}),strokes=[];let t=0,open=null;
 const act=pilot(g,HAND,seed,{press(x,y){g.press(q(x),q(y));open=[[t,q(x),q(y)]];strokes.push(open)},
  move(x,y){g.move(q(x),q(y));if(open.at(-1)[0]===t)open.pop();open.push([t,q(x),q(y)])},release(){g.release();open.push([t,...open.at(-1).slice(1)])}});
 while(g.phase==='play'&&t<SECONDS*60){t++;g.tick(1/60);act()}
 if(g.holding)strokes.pop(); // cut off by the clock
 return strokes.map(corners)}

export function* replay(j,demo){const g=new Takedown(j,{seed:demo.seed});let s=0,k=0;
 for(let t=1;t<=demo.ticks;t++){const ev=g.tick(1/60),line=demo.strokes[s];
  if(line&&t>=line[0][0]){while(k<line.length-1&&t>line[k+1][0])k++;const a=line[k],b=line[k+1]??a;
   if(t===line[0][0])ev.push(...g.press(a[1],a[2]));
   else{const f=(t-a[0])/(b[0]-a[0]);ev.push(...g.move(a[1]+(b[1]-a[1])*f,a[2]+(b[2]-a[2])*f))}
   if(t>=line.at(-1)[0]){ev.push(...g.release());s++;k=0}}
  yield{t,ev,g}}}

// what an example has to show, per rule: points for the moments that explain it
const SHOW={courier:{deliver:3},tumbler:{click:2},lights:{lit:3,good:1},argus:{blind:4,good:1},infection:{burn:3},dark:{good:1,ping:1},
 brood:{whole:4,good:1},hydra:{expose:4,heart:4,good:1},pattern:{click:3},interest:{triple:4,good:1},tripwire:{good:3},
 midas:{vault:3,rich:2},thaw:{melt:2,good:1},drift:{good:1},snap:{held:4,good:1},zero:{burn:2,good:1}};
const BAD=new Set(['wrong','jam','drop','clank','overrun','cut']);
const NOTES={'BLIND HIT ×2':'blind','WHOLE BODY ×2':'whole','HEART HIT ×2':'heart'};

export function judge(j,demo){const show=SHOW[j.rule];let score=0,end=0,first=0;const seen={};
 for(const{t,ev,g}of replay(j,demo)){if(g.phase!=='play'&&g.phase!=='breach')break;
  for(const e of ev){if(BAD.has(e.t))return{score:-1};
   const names=[e.t];if(e.gain!==undefined){if(!e.good)return{score:-1};names.push('good');if(e.n<2)score-=1.5;if(NOTES[e.note])names.push(NOTES[e.note]);
    if(/IN THE LIGHT/.test(e.note))names.push('lit');if(/BURNED/.test(e.note)&&e.gain>=4)names.push('burn');if(/FROZEN/.test(e.note))names.push('held');
    if(e.kinds.filter(k=>k==='bar').length>=3)names.push('triple');if(j.rule==='midas'&&g.rule.open>0&&!ev.some(x=>x.t==='vault'))names.push('rich')}
   for(const n of names)if(show[n]&&(seen[n]=(seen[n]||0)+1)<=3){score+=show[n]/seen[n];end=t;first||=t}}}
 const kinds=Object.keys(show).filter(k=>seen[k]).length;
 return{score:score+kinds*3-Math.max(0,first-240)/120,end,seen}}

if(process.argv[2]&&process.argv[1].endsWith('takedown-demos.mjs')){const out=JOBS.map(j=>{let best={score:-1};
 for(let seed=1;seed<=SEEDS;seed++){const demo={job:j.id,seed,ticks:SECONDS*60,strokes:record(j,seed)},r=judge(j,demo);if(r.score>best.score)best={...r,demo}}
 const{demo,end,seen,score}=best;if(!demo)throw Error('no example for '+j.name);
 demo.ticks=Math.min(SECONDS*60,Math.max(end+75,540));demo.strokes=demo.strokes.filter(s=>s.at(-1)[0]<=demo.ticks);
 console.log(j.name.padEnd(12),'seed',demo.seed,(demo.ticks/60).toFixed(1)+'s','strokes',demo.strokes.length,'score',score.toFixed(1),JSON.stringify(seen));return demo});
 writeFileSync(process.argv[2],JSON.stringify(out))}
