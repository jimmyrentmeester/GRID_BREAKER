// Flow of the TAKEDOWN prototype: targets, corp, briefing, job, result.
import {Takedown,CORPS,WEAPONS,DEFENCES,JOBS,job,bossOf,jobsOf,starsFor,rollLoot} from './takedown.mjs';
import {pace,PAL} from './gfx.js';
import {audio,snd,sound,osc,noise} from './audio.js';
import {S,L,TINT,enter,layout,resize,juice,draw,pull,after,shatterAt,dive,beatOf,text} from './scene.js';

const $=id=>document.getElementById(id),hex=c=>'#'+c.map(v=>Math.round(Math.min(1,v)*255).toString(16).padStart(2,'0')).join('');
const X={fork:['Fork','Every detonation arcs to a neighbouring daemon.','M5 20v-7l7-5 7 5v7M12 8V3'],amp:['Amplifier','Each extra link multiplies harder.','M3 12h3l3-8 5 16 3-8h4'],ghost:['Ghost line','Pass through one firewall per job.','M6 21V10a6 6 0 0 1 12 0v11l-3-2-3 2-3-2zM10 11h.1M14 11h.1'],cold:['Cold boot','The grid slows down while you hold a line.','M12 2v20M3.500 7l17 10M20.500 7l-17 10'],leech:['Leech','Every link feeds you more RAM.','M12 3c5 6 6 9 6 12a6 6 0 0 1-12 0c0-3 1-6 6-12z'],circuit:['Short circuit','Close a loop with 3 links. Loops hit harder.','M20 12a8 8 0 1 1-3-6.200M20 3v5h-5'],buffer:['Deep buffer','5 seconds more RAM.','M4 7h16v10H4zM8 7v10M12 7v10M16 7v10'],honeypot:['Honeypot','Caches spawn far more often.','M12 2l8.500 5v10L12 22 3.500 17V7z'],reboot:['Reboot','Once per job: survive running out of RAM.','M12 3v9M6.500 6.500a8 8 0 1 0 11 0'],surge:['Surge','Fever charges 35% faster.','M13 2L5 14h6l-1 8 8-12h-6z'],primer:['Primer','Every line starts one link stronger.','M12 4v16M4 12h16'],burner:['Burner','Lines of 5 or more burn the firewalls beside them.','M12 2c1 5 6 6 6 12a6 6 0 0 1-12 0c0-3 2-4 3-6 1 2 2 2 3 3 1-3 0-6 0-9z']};
const svg=k=>`<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${X[k][2]}"/></svg>`;
const ICON={courier:[2,[.85,.95,1]],tumbler:[1,PAL.b],lights:[0,PAL.a],infection:[3,PAL.red],dark:[0,[.35,.45,.6]],brood:[4,PAL.worm],pattern:[5,TINT.aurum],interest:[6,TINT.aurum],tripwire:[3,PAL.red],thaw:[7,TINT.kryos],drift:[0,TINT.kryos],snap:[2,TINT.kryos]};
const HINT={courier:'Start on IN, end on OUT',tumbler:'Big number = links you need',lights:'Fingertip out of the light',dark:'Remember what the pulse shows',infection:'Loop: end where you began',brood:'Start at the ringed tail',argus:'It hunts your fingertip',hydra:'Tail first. Never the head',pattern:'Watch, then draw 1, 2, 3',interest:'Higher numbers pay more',tripwire:'Let go when your line turns gold',midas:'Open it with the keys first',thaw:'Lines only melt ice beside them',drift:'Hold a row to stop it',snap:'Frost means: stop moving',zero:'Lines of 3 or more heat it up'};
const TAUNT={argus:['I SEE YOU','SUCH SMALL HANDS','LOOK AT ME'],hydra:['STILL HUNGRY','CUT. I GROW.','COME CLOSER'],midas:['EVERYTHING HAS A PRICE','YOU CANNOT AFFORD ME','COUNT IT AGAIN'],zero:['BE STILL','I HAVE TIME','COLDER']};

// ---------- progress ----------
const KEY='takedown.v1',fresh=()=>({stars:{},full:{},ex:{},weapon:null,plays:0});let save=fresh();
try{save={...fresh(),...JSON.parse(localStorage.getItem(KEY)||'{}')}}catch(e){}
const keep=()=>{try{localStorage.setItem(KEY,JSON.stringify(save))}catch(e){}};
const done=id=>save.stars[id]>0,exOf=c=>save.ex[c]??={},owned=()=>CORPS.filter(c=>c.weapon&&bossOf(c.id)&&done(bossOf(c.id).id)).map(c=>c.weapon);
const stars=n=>`<span class="st" aria-label="${n} of 3 stars">${[0,1,2].map(i=>i<n?'<i>\u2605</i>':'\u2605').join('')}</span>`;
const defencesUp=c=>jobsOf(c).filter(j=>!done(j.id)).map(j=>j.off);

// ---------- screens ----------
let screen='map',cur=null,fullAlert=false,fell=null;
function go(id){screen=id;for(const s of document.querySelectorAll('.sheet')){s.hidden=s.id!==id;s.scrollTop=s.scrollLeft=0}$('hud').hidden=$('ram').hidden=id!=='play';$('shade').classList.toggle('on',id==='brief'||id==='result');if(id!=='play')S.G=null;if(id!=='result')S.over=false;document.body.style.setProperty('--t',hex(TINT[S.corp]))}

function map(){go('map');$('corps').innerHTML=CORPS.map(c=>{const b=bossOf(c.id),n=b?JOBS.filter(j=>j.corp===c.id).reduce((a,j)=>a+(save.stars[j.id]||0),0):0,won=b&&done(b.id);
  return`<button data-c="${c.id}" style="--t:${hex(TINT[c.id])}" ${b?'':'disabled'}><div class="spot"></div><div><em>${c.trade}</em><b>${c.name}</b><span>${b?(won?`${c.boss} is down. `:`Guarded by ${c.boss}. `)+n+'/12 stars':'Not in this version yet'}</span></div></button>`}).join('');
 S.props=[...document.querySelectorAll('#corps .spot')].map((el,i)=>({el,boss:CORPS[i].id,o:{dmg:bossOf(CORPS[i].id)&&done(bossOf(CORPS[i].id).id)?.9:0}}));
 const w=owned(),free=CORPS.every(c=>done(bossOf(c.id).id));$('intro').textContent=free?'All four are down. The grid is yours. They will be on full alert if you go back.':'Four megacorps own the grid. Break them one by one and keep what you steal.';$('bag').textContent=w.length?'Stolen: '+w.map(k=>WEAPONS[k].name).join(', '):''}

function corp(id){S.corp=id;const c=CORPS.find(c=>c.id===id),b=bossOf(id),up=defencesUp(id);go('corp');$('bossName').textContent=c.boss;$('bossLine').textContent=done(b.id)?'Beaten. Come back for the stars you missed.':c.line;
 $('jobs').innerHTML=jobsOf(id).map(j=>`<button data-j="${j.id}" class="${done(j.id)?'done':''}"><div class="spot"></div><div><b>${j.name}</b><span>${DEFENCES[j.off].name}</span></div>${stars(save.stars[j.id]||0)}</button>`).join('');
 $('attack').innerHTML=`Attack ${c.boss}<small>${up.length?up.length+(up.length>1?' defences':' defence')+' still online':'All defences down'}</small>`;
 const guards=jobsOf(id).map(j=>({up:!done(j.id)||fell===j.id}));
 S.props=[{el:$('bossSpot'),boss:id,guards,o:{dmg:done(b.id)?.8:.28*(3-up.length)/3}},...[...document.querySelectorAll('#jobs .spot')].map((el,i)=>{const[shape,col]=ICON[jobsOf(id)[i].rule];return{el,shape,c:col,seed:i*2,a:done(jobsOf(id)[i].id)?.35:1}})];
 // coming back from a job: its shard goes out in front of you
 if(fell){const g=guards[jobsOf(id).findIndex(j=>j.id===fell)];fell=null;after(.7,()=>{if(screen!=='corp')return;g.up=false;shatterAt(g.x,g.y)})}}

function brief(j){cur=j;fullAlert=false;go('brief');const n=save.stars[j.id]||0;$('bKind').textContent=CORPS.find(c=>c.id===j.corp).name+(j.boss?' boss':' job');$('bName').textContent=j.name;$('bVerb').textContent=j.verb;$('bDetail').textContent=j.detail;
 $('bGoals').innerHTML=[['Finish it',n>0],['No cuts',n>1],[`Under ${j.par} s`,n>2]].map(([t,g])=>`<li class="${g?'got':''}"><i>\u2605</i>${t}</li>`).join('');extra();
 if(j.boss)S.props=[{el:$('briefSpot'),boss:j.corp,o:{}}];else{const[shape,c]=ICON[j.rule];S.props=[{el:$('briefSpot'),shape,c}]}}
function extra(){const j=cur,w=owned();let h='';
 if(j.boss){const up=fullAlert?jobsOf(j.corp).map(k=>k.off):defencesUp(j.corp);h+=`<p>${up.length?'Defences online: '+up.length+' of 3':'All defences are down'}</p><div class="chips">${jobsOf(j.corp).map(k=>`<span class="${up.includes(k.off)?'up':'down'}">${DEFENCES[k.off].name}</span>`).join('')}${!done(j.id)?'':`<button id="alert" aria-pressed="${fullAlert}">Full alert${save.full[j.id]?' \u2605':''}</button>`}</div>`}
 if(w.length)h+=`<div class="chips">${w.map(k=>`<button data-w="${k}" aria-pressed="${save.weapon===k}">${WEAPONS[k].name}</button>`).join('')}</div>${save.weapon?`<p>${WEAPONS[save.weapon].detail}</p>`:'<p>Pick a stolen weapon to bring along.</p>'}`;
 $('bExtra').innerHTML=h}

function play(){audio();const j=cur,ups=!j.boss?[]:fullAlert?jobsOf(j.corp).map(k=>k.off):defencesUp(j.corp);save.plays++;keep();S.corp=j.corp;
 S.G=new Takedown(j,{seed:Date.now()%1e9,ex:exOf(j.corp),weapon:owned().includes(save.weapon)?save.weapon:null,defences:ups});S.finger=null;pid=null;S.onDone=finish;go('play');enter();hud(true);snd.fever();tip(HINT[j.rule],9);
 if(j.boss){snd.boss();taunt=3}}

function finish(won){const g=S.G;if(!g||screen!=='play')return;const j=g.job,n=won?starsFor(j,g):0,first=won&&!done(j.id),bossDown=won&&j.boss,c=CORPS.find(c=>c.id===j.corp);
 if(won){save.stars[j.id]=Math.max(save.stars[j.id]||0,n);if(j.boss&&fullAlert)save.full[j.id]=true;if(first&&j.boss)save.weapon=c.weapon}keep();
 go('result');S.over=!won;S.props=[j.boss?{el:$('rSpot'),boss:j.corp,o:won?{dmg:1,open:.35,gaze:[.1,.6]}:{}}:{el:$('rSpot'),shape:ICON[j.rule][0],c:ICON[j.rule][1],a:won?1:.5}];$('rKind').textContent=won?(j.boss?c.name+' has fallen':'Job done'):'Out of RAM';$('rName').textContent=won?j.name:Math.round(100-100*g.core/g.coreMax)+'% done';
 $('stars').innerHTML=[['Finished',won],['Never cut',won&&g.stats.cuts===0],[`${Math.round(g.clock)} of ${j.par} s`,won&&g.clock<=j.par]].map(([t,on])=>`<div class="${on?'on':''}"><b>\u2605</b>${t}</div>`).join('');$('stars').hidden=!won;
 if(won)for(let i=0;i<n;i++)after(.25+i*.22,()=>snd.star(i));
 const spare=CORPS.find(k=>k.weapon&&!owned().includes(k.weapon)&&k.id!==j.corp);const near=!won&&g.core/g.coreMax<.25;
 $('rNews').textContent=bossDown?(first?`You took ${WEAPONS[c.weapon].name}. ${WEAPONS[c.weapon].detail}`:fullAlert?'Beaten on full alert. Nothing left to prove here.':''):won?(first?DEFENCES[j.off].down.replace(/^It/,c.boss):''):near?'So close.':j.boss&&defencesUp(j.corp).length?`Every job you finish switches off one of ${c.boss}'s defences.`:j.boss&&spare?`${spare.name} holds a weapon you can bring to this fight.`:j.detail;
 if(bossDown&&first)snd.steal();
 const loot=first&&!j.boss;$('lootTitle').hidden=!loot;$('cards').innerHTML='';$('next').hidden=loot;$('again').hidden=loot;
 if(first&&!j.boss)fell=j.id;
 if(loot)$('cards').innerHTML=rollLoot(j.id*97+save.plays,exOf(j.corp)).map(k=>`<button data-x="${k}">${svg(k)}<span><b>${X[k][0]}</b>${X[k][1]}</span></button>`).join('');
 $('next').textContent=won?(j.boss?'Next target':'Continue'):'Try again';$('again').textContent=won?'Play it again':`Back to ${c.name}`;
 $('next').onclick=()=>{snd.tap();won?(j.boss?map():corp(j.corp)):play()};$('again').onclick=()=>{snd.tap();won?brief(j):corp(j.corp)}}

// ---------- heads-up display ----------
let shown=0,key='',tipT=0,taunt=0;
function tip(s,t=5){$('tip').textContent=s;tipT=t}
function hud(force){const g=S.G,j=g.job,v=g.coreMax-g.core;if(force)shown=0;shown=Math.abs(v-shown)<1?v:shown+(v-shown)*.2;const f=Math.max(0,g.ram/g.ramMax);
 $('score').textContent=Math.round(shown).toLocaleString('en-US')+(j.goal<200?'/'+j.goal:'');$('rf').style.transform=`scaleX(${f})`;$('ram').className=f<.25?'low':f<.5?'mid':'';$('rs').textContent=Math.ceil(g.ram)+'s';
 $('hf').style.transform=`scaleX(${g.fever>0?Math.min(1,g.fever/g.c.feverTime):j.rule==='infection'?Math.min(1,g.rule.count/g.rule.limit):g.heat})`;
 const k=j.id+JSON.stringify(g.ex)+g.weapon;if(k===key&&!force)return;key=k;$('where').textContent=CORPS.find(c=>c.id===j.corp).name;$('what').textContent=j.name;$('unit').textContent=j.goal<200?j.unit:'of '+j.goal.toLocaleString('en-US');
 $('ex').innerHTML=Object.entries(g.ex).filter(([,l])=>l).map(([e,l])=>`<i title="${X[e][0]}">${svg(e)}${l>1?`<b>${l}</b>`:''}</i>`).join('')}

// ---------- music: a pulse that opens up with your chain ----------
let beat=0,step=0;
function groove(dt){if(!sound.ready||screen!=='play'||S.G?.phase!=='play')return;beat-=dt;if(beat>0)return;const boss=S.G.isBoss;beat+=60/(boss?132:118)/2;const f=(boss?[49,49,58.3,49,46.2,49,69.3,65.4]:[55,55,65.4,55,73.4,55,65.4,82.4])[step%8],o=beatOf();
 osc(f,.2,{v:.17,cut:300+o*1500+(boss?250:0),q:7});if(step%2===0)osc(105,.11,{type:'sine',v:.30,to:42});if(step%4===2)noise(.05,{v:.04+.05*o,cut:9000,to:5000,type:'highpass'});if(boss&&step%8===6)osc(f*4,.12,{v:.05,cut:2200});step++}

// ---------- input ----------
let pid=null;const at=e=>[(e.clientX-L.bx)/L.cell,(e.clientY-L.by)/L.cell],stage=$('stage');
stage.addEventListener('pointerdown',e=>{audio();const g=S.G;if(screen!=='play'||g?.phase!=='play'||pid!==null)return;e.preventDefault();const[x,y]=at(e);if(y<-.4)return;pid=e.pointerId;try{stage.setPointerCapture(pid)}catch(_){}S.finger={x:e.clientX,y:e.clientY};juice(g.press(x,y))});
stage.addEventListener('pointermove',e=>{if(e.pointerId!==pid||!S.G)return;for(const c of(e.getCoalescedEvents?.()||[]).concat(e)){S.finger={x:c.clientX,y:c.clientY};juice(S.G.move(...at(c)))}});
const up=e=>{if(e.pointerId!==pid)return;pid=null;if(S.G)juice(S.G.release());S.finger=null};stage.addEventListener('pointerup',up);stage.addEventListener('pointercancel',up);
document.addEventListener('touchmove',e=>{if(screen==='play')e.preventDefault()},{passive:false});
const pick=(box,attr,f)=>$(box).addEventListener('click',e=>{const b=e.target.closest(`[${attr}]`);if(b&&!b.disabled){audio();snd.tap();f(b.getAttribute(attr))}});
pick('corps','data-c',c=>{dive();corp(c)});pick('jobs','data-j',i=>brief(job(+i)));
pick('cards','data-x',k=>{const ex=exOf(S.corp);ex[k]=(ex[k]||0)+1;keep();snd.pick();corp(S.corp)});
pick('bExtra','data-w',k=>{save.weapon=save.weapon===k?null:k;keep();extra()});
$('bExtra').addEventListener('click',e=>{if(e.target.id==='alert'){fullAlert=!fullAlert;snd.tap();extra()}});
$('toMap').onclick=()=>{snd.tap();map()};$('toCorp').onclick=()=>{snd.tap();corp(cur.corp)};$('attack').onclick=()=>{audio();snd.tap();brief(bossOf(S.corp))};$('jack').onclick=play;$('quit').onclick=()=>{snd.tap();brief(cur)};
$('mute').onclick=()=>{sound.off=!sound.off;$('mute').textContent=sound.off?'Sound off':'Sound on'};
let sure=0;$('reset').onclick=()=>{if(Date.now()-sure>4000){sure=Date.now();$('reset').textContent='Tap again to erase';setTimeout(()=>$('reset').textContent='Erase progress',4000);return}sure=0;save=fresh();keep();$('reset').textContent='Erase progress';map()};

// ---------- loop ----------
let last=0,paused=false,manual=false;document.addEventListener('visibilitychange',()=>{paused=document.hidden;last=0});
function tick(dt){groove(dt);dt=pull(dt);const g=S.G;if(g&&!paused&&screen==='play'){juice(g.tick(dt));if(S.G===g&&screen==='play'){hud();
   if(tipT>0){tipT-=dt;if(tipT<=0)$('tip').textContent=''}
   if(g.isBoss&&g.phase==='play'){taunt-=dt;if(taunt<=0){taunt=11+Math.random()*7;const t=TAUNT[g.job.rule];text(L.cx,L.cy-L.R*1.05,t[Math.floor(Math.random()*t.length)],TINT[S.corp],19,1.9,-10)}}}}draw(dt)}
function loop(t){if(!manual){const dt=last?Math.min(.05,(t-last)/1000):.016;last=t;if(screen==='play')pace(dt);tick(dt)}requestAnimationFrame(loop)}
addEventListener('resize',resize);resize();map();requestAnimationFrame(loop);
window.TD={S,L,save,tick,juice,corp,brief,map,play,job,manual(v){manual=v},setSave(v){save={...fresh(),...v}},get screen(){return screen}};
