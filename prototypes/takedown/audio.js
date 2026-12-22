// Sound of the BREACH web version: dark synth plucks on a minor scale.
let AC=null,MX,LP;const SC=[0,3,5,7,10,12,15,17,19,22,24,27,29,31,34,36];export const nt=(i,b=110)=>b*Math.pow(2,SC[Math.min(SC.length-1,Math.max(0,i))]/12);let muted=false;
export const sound={get off(){return muted},set off(v){muted=v},get ready(){return !!AC&&!muted}};
export function audio(){if(AC){if(AC.state==='suspended')AC.resume().catch(()=>{});return}try{AC=new(window.AudioContext||window.webkitAudioContext)();MX=AC.createGain();MX.gain.value=.5;const c=AC.createDynamicsCompressor();MX.connect(c);c.connect(AC.destination);LP=AC.createBiquadFilter();LP.type='lowpass';LP.frequency.value=260;LP.Q.value=6;LP.connect(MX);AC.resume().catch(()=>{})}catch(e){AC=null}}
export function osc(f,d,{type='sawtooth',v=.2,cut=1800,to=null,at=0,q=2}={}){if(!AC||muted)return;const t=AC.currentTime+at,o=AC.createOscillator(),o2=AC.createOscillator(),g=AC.createGain(),l=AC.createBiquadFilter();o.type=o2.type=type;o.frequency.setValueAtTime(f,t);o2.frequency.setValueAtTime(f*1.008,t);if(to){o.frequency.exponentialRampToValueAtTime(to,t+d);o2.frequency.exponentialRampToValueAtTime(to*1.01,t+d)}l.type='lowpass';l.Q.value=q;l.frequency.setValueAtTime(cut,t);l.frequency.exponentialRampToValueAtTime(Math.max(80,cut*.18),t+d);g.gain.setValueAtTime(v,t);g.gain.exponentialRampToValueAtTime(.0008,t+d);o.connect(l);o2.connect(l);l.connect(g);g.connect(MX);o.start(t);o2.start(t);o.stop(t+d);o2.stop(t+d)}
let NB=null;export function noise(d,{v=.2,cut=2000,to=200,at=0,type='lowpass'}={}){if(!AC||muted)return;if(!NB){NB=AC.createBuffer(1,AC.sampleRate,AC.sampleRate);const a=NB.getChannelData(0);for(let i=0;i<a.length;i++)a[i]=Math.random()*2-1}const t=AC.currentTime+at,s=AC.createBufferSource(),g=AC.createGain(),l=AC.createBiquadFilter();s.buffer=NB;l.type=type;l.frequency.setValueAtTime(cut,t);l.frequency.exponentialRampToValueAtTime(to,t+d);g.gain.setValueAtTime(v,t);g.gain.exponentialRampToValueAtTime(.0008,t+d);s.connect(l);l.connect(g);g.connect(MX);s.start(t,Math.random()*.4);s.stop(t+d)}
export const snd={clutch:()=>{osc(880,.3,{v:.13,cut:5200});osc(1320,.4,{v:.10,cut:6000,at:.05});noise(.18,{v:.10,cut:9000,to:1200})},link:n=>{osc(nt(n+1,220),.16,{v:.16,cut:1300+n*350});osc(nt(n+1,440),.07,{type:'sine',v:.10})},pop:(i,n)=>{osc(nt(i+3,220),.24,{v:.15+.01*n,cut:2600+i*350});osc(90,.12,{type:'sine',v:.35,to:45});noise(.07,{v:.12,cut:6000,to:900})},hit:()=>osc(65,.12,{type:'sine',v:.3,to:40}),crack:()=>{noise(.12,{v:.3,cut:5000});osc(180,.12,{type:'square',v:.12,cut:900})},corrupt:()=>osc(110,.18,{type:'square',v:.06,cut:600,to:70}),warn:()=>{osc(660,.09,{type:'square',v:.05,cut:2500});osc(660,.09,{type:'square',v:.05,cut:2500,at:.16})},sweep:()=>{noise(.32,{v:.26,cut:7000,to:300});osc(240,.3,{v:.12,to:50})},cut:()=>{noise(.35,{v:.42,cut:3500,to:120});osc(130,.42,{v:.24,to:38,cut:1400});osc(184,.36,{v:.16,to:52,cut:1400})},fever:()=>[0,1,2,4,5].forEach((k,i)=>osc(nt(k+3,220),.32,{v:.16,cut:2600+i*500,at:i*.075})),breach:()=>{osc(70,1.1,{type:'sine',v:.7,to:26});noise(1.1,{v:.5,cut:9000,to:90});[0,2,3,5].forEach((k,i)=>osc(nt(k+5,220),.9,{v:.11,cut:4200,at:.05*i}))},pick:()=>{osc(330,.14,{v:.16});osc(495,.25,{v:.16,at:.07})},over:()=>osc(196,1.2,{v:.34,to:30,cut:1500})};

Object.assign(snd,{
 click:()=>{noise(.05,{v:.35,cut:7000,to:900});osc(1480,.09,{type:'square',v:.06,cut:6000});osc(110,.16,{type:'sine',v:.4,to:60});osc(740,.35,{v:.08,cut:5000,at:.05})},
 jam:()=>{osc(150,.16,{type:'square',v:.10,cut:700,to:90});osc(141,.16,{type:'square',v:.10,cut:700,to:84,at:.09})},
 deliver:n=>{for(let i=0;i<Math.min(6,n);i++)osc(nt(i*2+2,440),.16,{type:'sine',v:.12,at:i*.045});noise(.25,{v:.12,cut:800,to:7000})},
 ping:()=>{osc(1240,.7,{type:'sine',v:.10,to:1180});osc(1240,.5,{type:'sine',v:.04,at:.18})},
 clank:()=>{noise(.06,{v:.2,cut:5200,to:1800});osc(410,.08,{type:'square',v:.05,cut:2600})},
 slither:()=>noise(.09,{v:.05,cut:1500,to:500}),
 hiss:()=>{noise(.7,{v:.22,cut:7500,to:2200,type:'highpass'});osc(74,.7,{v:.2,cut:700,to:50})},
 blink:()=>{noise(.12,{v:.25,cut:2600,to:300});osc(300,.22,{v:.10,to:120})},
 stare:v=>osc(180+v*520,.09,{type:'square',v:.03+.05*v,cut:1400+v*2400}),
 boss:()=>{osc(41,1.6,{v:.4,cut:500,to:36,q:8});osc(61.5,1.6,{v:.25,cut:420,q:8});noise(.9,{v:.14,cut:500,to:90})},
 steal:()=>{[0,3,5,7,9,11].forEach((k,i)=>osc(nt(k,220),.6,{v:.13,cut:3800,at:i*.09}));osc(55,1.4,{type:'sine',v:.5,to:110})},
 star:i=>{osc(nt(5+i*2,440),.4,{type:'sine',v:.18});osc(nt(7+i*2,440),.5,{type:'sine',v:.10,at:.05});noise(.08,{v:.12,cut:9000,to:2000})},
 tap:()=>osc(660,.06,{type:'sine',v:.10,to:880}),
 note:i=>{osc(nt(i+4,220),.30,{type:'triangle',v:.16,cut:4200});osc(nt(i+4,440),.45,{type:'sine',v:.07})},
 vault:()=>{osc(55,1.1,{v:.4,cut:600,to:41,q:6});noise(.8,{v:.2,cut:600,to:4200});[2,4,5,7,9].forEach((k,i)=>osc(nt(k,330),.7,{v:.09,cut:5200,at:.12+i*.06}))},
 frost:()=>{osc(2100,.18,{type:'sine',v:.035,to:2500});noise(.12,{v:.05,cut:9000,to:6000,type:'highpass'})},
 melt:()=>{noise(.22,{v:.16,cut:8000,to:900});osc(1560,.16,{type:'triangle',v:.06,to:700,cut:6000})},
 slide:()=>noise(.13,{v:.045,cut:900,to:260}),
 chill:()=>{osc(1240,.9,{type:'sine',v:.05,to:1660});noise(.9,{v:.09,cut:1500,to:7000,type:'highpass'})},
 snap:()=>{noise(.16,{v:.34,cut:9000,to:2500,type:'highpass'});osc(1870,.5,{type:'triangle',v:.08,cut:7000,to:1780});osc(62,.4,{type:'sine',v:.4,to:40})},
 ember:n=>{noise(.3,{v:.10+.03*n,cut:700+n*500,to:180});osc(nt(n+2,110),.35,{v:.14,cut:900+n*500})}});
