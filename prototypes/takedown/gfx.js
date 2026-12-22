// WebGL2 renderer from the BREACH web version, plus the shapes TAKEDOWN needs:
// 9 = Argus' eye, 10 = searchlight, 11 = port, 12 = Hydra's heart, 13 = Midas' vault door, 14 = Zero's star,
// 15 = frost over the board. Pieces: 5 = key, 6 = gold bar, 7 = ice.
export const calm=matchMedia('(prefers-reduced-motion: reduce)').matches;
export const view={W:0,H:0};
const COMMON=`#version 300 es
precision highp float;precision highp int;
`;
const VS_FS=COMMON+`out vec2 v;void main(){vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2);v=p;gl_Position=vec4(p*2.-1.,0,1);}`;
const NOISE=`
float h11(float p){p=fract(p*.1031);p*=p+33.33;p*=p+p;return fract(p);}
float h21(vec2 p){vec3 q=fract(vec3(p.xyx)*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);}
vec3 h33(vec3 p){p=fract(p*vec3(.1031,.1030,.0973));p+=dot(p,p.yxz+33.33);return fract((p.xxy+p.yxx)*p.zyx);}
float n11(float x){float i=floor(x),f=fract(x);f=f*f*(3.-2.*f);return mix(h11(i),h11(i+1.),f);}
`;
// Tunnel: an analytic box corridor that ends in the core.
const FS_BG=COMMON+NOISE+`in vec2 v;out vec4 o;
uniform vec2 res;uniform vec4 vp;uniform vec4 board;uniform vec3 cA,cB,cC,cBG;uniform vec4 t;// time,camZ,warp,fever
uniform vec2 dm;// danger, layer seed
void main(){vec2 px=vec2(v.x,1.-v.y)*res;vec2 d=(px-vp.xy)/res.y;
 float a=t.z*.55*length(d)+.06*sin(t.x*.13);d=mat2(cos(a),-sin(a),sin(a),cos(a))*d;
 vec3 rd=vec3(d*1.2,1.);vec2 hb=vec2(.52,.86);
 vec2 q=hb/max(abs(rd.xy),1e-4);bool side=q.x<q.y;float dist=min(q.x,q.y);
 vec3 p=rd*dist;float z=dist+t.y;float u=side?p.y:p.x;float wall=side?(rd.x>0.?0.:1.):(rd.y>0.?2.:3.);
 float cu=.172;vec2 g=vec2(u/cu+.5,z*1.6);vec2 id=floor(g),f=fract(g)-.5;
 vec2 w=vec2(fwidth(u/cu),(fwidth(dist)+abs(t.z)*.03)*1.6);
 vec2 l=smoothstep(w*1.4+.012,vec2(0),.5-abs(f))/(1.+w*7.);
 float fog=exp(-dist*.17);float depth=smoothstep(.55,2.2,dist);
 float r=h21(id+wall*57.+dm.y*13.);
 vec3 col=cBG*.55;
 vec3 tint=mix(cB,cA,.5+.5*sin(z*.22+wall*1.7+dm.y));tint=mix(tint,cC,t.w*.75);
 col+=tint*(l.x*.20+l.y*.26)*fog*depth;
 // lit server panels
 float pan=smoothstep(.5,.36,max(abs(f.x),abs(f.y)));float on=step(.80,r)*(.5+.5*sin(t.x*(1.+r*5.)+r*60.));
 float bars=step(.45,fract(f.y*(4.+floor(r*5.))+.2))*step(h21(id+floor(f.y*6.)),.7);
 col+=mix(tint,cA,r)*pan*on*bars*.55*fog*depth;
 // packets racing down the lanes toward the core
 float lane=floor(g.x*2.),lr=h21(vec2(lane,wall+3.));float ph=fract(z*.09-t.x*(.10+.22*lr)+lr*7.);
 float pk=pow(ph,22.)*smoothstep(.34,.0,abs(fract(g.x*2.)-.5))*step(.5,lr);
 col+=mix(cA,cC,step(.86,lr))*pk*2.6*fog*depth;
 // the light at the end
 float r0=length((px-vp.xy)/vp.z);col+=mix(cA,mix(cB,cC,t.w),.35)*(.07*exp(-r0*1.2)+.10*exp(-r0*r0*1.1))*(1.+t.z*1.5);
 col*=1.+t.z*1.3;
 // quiet stage behind the board
 vec2 bd=abs(px-board.xy)-board.zw;float bs=length(max(bd,0.))+min(max(bd.x,bd.y),0.);
 col*=mix(.20,1.,smoothstep(-30.,40.,bs));
 col+=vec3(1.,.06,.10)*dm.x*.30*pow(length((px/res-.5)*vec2(1.5,1.1)),2.2);
 o=vec4(col,1.);}`;
const VS_I=COMMON+`layout(location=0)in vec4 a0;layout(location=1)in vec4 a1;layout(location=2)in vec4 a2;layout(location=3)in vec4 a3;
uniform vec2 res;uniform vec2 shake;out vec2 uv;flat out vec2 hs;flat out vec4 K,C,P;
void main(){vec2 c=vec2(gl_VertexID&1,(gl_VertexID>>1)&1)*2.-1.;uv=c;hs=a0.zw;K=a1;C=a2;P=a3;
 vec2 q=c*a0.zw;float s=sin(a1.x),k=cos(a1.x);q=vec2(q.x*k-q.y*s,q.x*s+q.y*k)+a0.xy+shake;
 gl_Position=vec4(q.x/res.x*2.-1.,1.-q.y/res.y*2.,0,1);}`;
const FS_I=COMMON+NOISE+`in vec2 uv;flat in vec2 hs;flat in vec4 K,C,P;out vec4 o;
uniform float T;uniform vec3 cA,cB,cC;
const float S3=.57735;
mat3 rot(vec3 a){vec3 s=sin(a),c=cos(a);return mat3(c.y*c.z,c.y*s.z,-s.y,s.x*s.y*c.z-c.x*s.z,s.x*s.y*s.z+c.x*c.z,s.x*c.y,c.x*s.y*c.z+s.x*s.z,c.x*s.y*s.z-s.x*c.z,c.x*c.y);}
vec3 pl(int s,int i){
 if(s==1)return i==0?vec3(1,0,0):i==1?vec3(0,1,0):vec3(0,0,1);
 if(s==0||(s==3&&i<4)){return S3*(i==0?vec3(1,1,1):i==1?vec3(1,-1,-1):i==2?vec3(-1,1,-1):vec3(-1,-1,1));}
 if(s==2){const float a=.5257,b=.8507;return i==0?vec3(0,a,b):i==1?vec3(0,a,-b):i==2?vec3(a,b,0):i==3?vec3(a,-b,0):i==4?vec3(b,0,a):vec3(b,0,-a);}
 const float a=.3568,b=.9342;return i==4?vec3(0,a,b):i==5?vec3(0,a,-b):i==6?vec3(a,b,0):i==7?vec3(a,-b,0):i==8?vec3(b,0,a):vec3(b,0,-a);}
int cnt(int s){return s==1?3:s==0?4:s==2?6:10;}
// slab-convex solid: returns entry/exit
bool hit(int s,float h,vec3 ro,vec3 rd,out float a,out float b,out vec3 na){a=-1e3;b=1e3;na=vec3(0,0,-1);int n=cnt(s);
 for(int i=0;i<n;i++){vec3 N=pl(s,i);float d=dot(N,rd),q=dot(N,ro);if(abs(d)<1e-4){if(abs(q)>h)return false;continue;}
  float t1=(-h-q)/d,t2=(h-q)/d;float sg=-sign(d);if(t1>t2){float m=t1;t1=t2;t2=m;}if(t1>a){a=t1;na=N*sg;}b=min(b,t2);}return b>a;}
float edge(int s,float h,vec3 p){float m1=0.,m2=0.;int n=cnt(s);for(int i=0;i<n;i++){float d=abs(dot(pl(s,i),p));if(d>m1){m2=m1;m1=d;}else m2=max(m2,d);}return h-m2;}
bool tet(float sg,float h,vec3 ro,vec3 rd,out float a,out float b,out vec3 na){a=-1e3;b=1e3;for(int i=0;i<4;i++){vec3 N=pl(0,i)*sg;float d=dot(N,rd),q=h-dot(N,ro);
  if(abs(d)<1e-4){if(q<0.)return false;continue;}float t=q/d;if(d<0.){if(t>a){a=t;na=N;}}else b=min(b,t);}return b>a;}
float tedge(float sg,float h,vec3 p){float m1=-9.,m2=-9.;for(int i=0;i<4;i++){float d=dot(pl(0,i)*sg,p);if(d>m1){m2=m1;m1=d;}else m2=max(m2,d);}return h-m2;}
vec3 env(vec3 r,vec3 c){float y=r.y;vec3 e=mix(cB,cA,.5+.5*y)*.35;e+=vec3(1.)*smoothstep(.06,.0,abs(y+.35))*.55;e+=c*smoothstep(.5,1.,-r.z)*.3;return e;}
vec4 solid(int s,float h,mat3 R,vec2 p,vec3 c,float lw,float heat){vec3 ro=vec3(p,-3.),rd=normalize(vec3(p*.10,1.));vec3 l=ro*R,d=rd*R;float a,b;vec3 n;
 if(!hit(s,h,l,d,a,b,n))return vec4(0);vec3 pa=l+d*a,pb=l+d*b;float ef=edge(s,h,pa),eb=edge(s,h,pb);vec3 N=R*n;float fr=pow(1.-abs(N.z),2.5);
 float E=smoothstep(lw,lw*.25,ef),B=smoothstep(lw*1.3,0.,eb);float th=b-a;
 float li=max(0.,dot(N,normalize(vec3(-.5,-.75,-.45))));vec3 q=env(reflect(rd,N),c)*(.10+.7*fr);q+=c*(.04+.34*li*li+.16*fr);q+=c*exp(-dot(pa+pb,pa+pb)*.25*9.)*(.30+heat*.7);
 q+=c*B*.30;q+=c*E*1.7+vec3(1)*E*E*.45;return vec4(q,.86+.14*E);}
// Zero's body: long spikes on the axes, shorter ones between them, a faceted middle
float star(vec3 h,float len){vec3 b=abs(h),a=b;a=a.x<a.y?a.yxz:a;a=a.x<a.z?a.zyx:a;float s1=(a.x/len+(a.y+a.z)*2.6-1.)*.27;float s2=(dot(b,vec3(.57735))+max(b.x,max(b.y,b.z))*.35-.72)*.8;
 float u=abs(h.x+h.y)*.7071,v=abs(h.x-h.y)*.7071;float s3=(max(u,v)/(len*.74)+(min(u,v)+b.z)*3.1-1.)*.23;return min(min(s1,s2),s3);}
void ink(inout vec4 a,vec3 c,float al){a.rgb+=c;a.a=max(a.a,al);}
float arc(vec2 p,float r,float w,float fr){float d=abs(length(p)-r);float an=atan(p.x,-p.y)/6.28318;an=an<0.?an+1.:an;return smoothstep(w,w*.3,d)*step(an,fr);}
void main(){int k=int(K.y+.5);vec4 q=vec4(0);vec3 c=C.rgb;vec2 px=uv*hs;
 if(k==0){ // socket
  vec2 hb=hs-3.;float r=hb.x*.22;vec2 e=abs(px)-hb+r;float d=length(max(e,0.))+min(max(e.x,e.y),0.)-r;
  float ln=smoothstep(1.3,.2,abs(d+1.));float corner=smoothstep(hb.x*.42,hb.x*.72,min(abs(px.x),abs(px.y)));
  float in_=smoothstep(1.,-1.,d);q.rgb=c*ln*(.13+.75*corner+P.y*.9);q.rgb+=c*in_*(.022+.07*P.x+.13*P.y)*(1.+.8*uv.y);
  q.rgb+=c*in_*P.z*.9*exp(-d*d*.004);q.a=in_*.55;
  float dt=smoothstep(1.8,.6,length(px))*(1.-P.x);q.rgb+=c*dt*.5;q*=C.a;}
 else if(k==1){ // node
  int s=int(P.x+.5);float life=P.y,ln=P.z,ap=P.w;vec2 p=uv*1.10;float sc=ap*(1.+.12*ln);p/=max(sc,.02);
  float sp=.7+ln*3.2;vec3 A=vec3(.5+.25*sin(T*.9+K.z),T*sp+K.z*3.,.35*sin(T*.6+K.z));vec3 cc=c*(1.+ln*.35);
  vec4 m=vec4(0);
  if(s==0)m=solid(0,.50,rot(A),p,cc,.075,ln);
  else if(s==1){m=solid(0,.30,rot(A*vec3(1,-1.6,1)),p,cC,.06,.6);vec4 b=solid(1,.52,rot(vec3(.62,T*.45+K.z,0.)),p,cc,.075,0.);m=vec4(mix(m.rgb*.9,vec3(0),0.)*b.a+b.rgb,max(m.a,b.a));}
  else if(s==2)m=solid(2,.66,rot(A*vec3(1,1.5,1)),p,cc,.06,.7+.3*sin(T*9.));
  else if(s==3){float pu=1.+.07*sin(T*8.+K.z);vec3 ro=vec3(p/pu,-3.),rd=vec3(0,0,1);mat3 R=rot(vec3(T*.8+K.z,T*1.1,T*.5));vec3 l=ro*R,d=rd*R;float a,b,a2,b2;vec3 n,n2;bool h1=tet(1.,.31,l,d,a,b,n),h2=tet(-1.,.31,l,d,a2,b2,n2);
    if(h1||h2){float sg=1.;if(!h1||(h2&&a2<a)){a=a2;n=n2;sg=-1.;}vec3 pa=l+d*a;float E=smoothstep(.085,.02,tedge(sg,.31,pa));vec3 N=R*n;float fr=1.-abs(N.z);
     m=vec4(c*(.05+.35*fr*fr)+c*E*2.3+vec3(1,.6,.5)*E*E*.5+c*.8*exp(-dot(pa,pa)*7.),.92);}}
  else if(s==5){ // key: life = how brightly it is lit
    vec2 e=abs(p);float dm=(e.x+e.y)*.7071,li=max(life,ln);float d=dm-.62;float in_=smoothstep(.02,-.02,d);float hole=min(length(p-vec2(0,-.12))-.13,max(abs(p.x)-.055-.05*(p.y),abs(p.y-.12)-.2));
    float sh=.5+.5*dot(normalize(p+.001),vec2(-.6,-.8));vec3 g=cc*(.10+.22*sh*smoothstep(.2,.62,dm)+.55*li);g+=cc*smoothstep(.05,.0,abs(d+.03))*(1.1+1.5*li)+cc*smoothstep(.03,.0,abs(d+.14))*.5+vec3(1)*smoothstep(.03,.0,abs(d+.03))*li;
    g=mix(g,cc*.02+vec3(1)*li*.9,smoothstep(.02,-.02,hole));m=vec4(g*in_,in_);}
  else if(s==6){ // gold bar
    mat3 R=rot(vec3(.62+.08*sin(T*.9+K.z),.55+.35*sin(T*.7+K.z),0.));vec3 sc3=vec3(1.,1.9,1.35);vec3 l=(vec3(p,-3.)*R)*sc3,d3=(vec3(0,0,1)*R)*sc3;float a,b;vec3 n;
    if(hit(1,.62,l,d3,a,b,n)){vec3 pa=l+d3*a;vec3 N=normalize(R*(n*sc3));float ef=edge(1,.62,pa);float li=max(0.,dot(N,normalize(vec3(-.4,-.8,-.45))));float gl2=smoothstep(.10,.0,abs(fract((pa.x+pa.y*.4)*.35-T*.35+K.z*.1)-.5)*2.-.0);
     m=vec4(cc*(.12+.75*li)+cc*smoothstep(.08,.01,ef)*1.5+vec3(1)*smoothstep(.035,.0,ef)*.6+vec3(1.,.9,.6)*gl2*.35,1.);}}
  else if(s==7){ // ice: life = how whole it still is
    vec2 e=abs(p);float d=max(max(e.x,e.y),(e.x+e.y)*.76)-.70;float in_=smoothstep(.02,-.02,d);vec2 g=p*2.3+K.z;vec2 ip=floor(g),fp=fract(g);float m1=9.,m2=9.,id=0.;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){vec2 of=vec2(x,y);vec3 h=h33(vec3(ip+of,K.z));float dd=length(of+h.xy-fp);if(dd<m1){m2=m1;m1=dd;id=h.z;}else m2=min(m2,dd);}
    float fc=smoothstep(.10,.0,m2-m1);float br=life<0.?0.:1.-life;vec3 g3=cc*(.10+.30*id+.22*max(0.,-p.y+.2))+cc*fc*(.25+1.6*br)+vec3(1)*fc*br*.7;
    g3+=mix(cc,vec3(1),.5)*smoothstep(.06,.0,abs(d+.035))*1.1+vec3(1)*smoothstep(.12,.0,abs(p.x+p.y*.8+.42))*.22;m=vec4(g3*in_,in_*.93);}
  else{for(int i=0;i<4;i++){float f=float(i);vec2 o2=vec2((f-1.5)*.36,.20*sin(T*7.-f*1.25+K.z));vec4 b=solid(0,.27-.03*f,rot(vec3(T*2.+f,T*1.4+f,0.)),p-o2,cc,.055,.4);m.rgb=m.rgb*(1.-b.a)+b.rgb;m.a=max(m.a,b.a);}}
  q=m;
  float rr=1.22;float base=smoothstep(.035,.0,abs(length(uv*1.5)-rr));vec3 rc=mix(vec3(1.,.13,.2),c,smoothstep(.12,.45,life));
  float bl=life<.3?.6+.4*sin(T*26.):1.;
  if(s>4){q.rgb+=c*exp(-dot(uv,uv)*4.)*.12*ap;}
  else if(ln<.5){q.rgb+=c*base*.10*ap;q.rgb+=rc*arc(uv*1.5,rr,.05,life)*1.0*bl*ap;}
  else{q.rgb+=mix(c,vec3(1),.5)*smoothstep(.06,.0,abs(length(uv*1.5)-rr))*1.2;}
  q.rgb+=c*exp(-dot(uv,uv)*3.2)*(.08+.10*ln)*ap*smoothstep(1.,.75,length(uv));q*=smoothstep(0.,.1,ap)*C.a;}
 else if(k==2){float d=length(uv);q.rgb=c*C.a*pow(max(0.,1.-d),2.2);}
 else if(k==3){float d=length(vec2(uv.x,uv.y));float x=1.-abs(uv.x);q.rgb=c*C.a*(smoothstep(1.,0.,abs(uv.y))*x*x*1.6+pow(max(0.,1.-d),6.)*2.);}
 else if(k==4){float d=abs(length(uv)-P.x);float w=P.y;q.rgb=c*C.a*(smoothstep(w,0.,d)*1.3+smoothstep(w*5.,0.,d)*.25)*smoothstep(1.,.96,length(uv));}
 else if(k==5){ // live wire
  float L=hs.x,x=px.x+K.z*37.;float env2=smoothstep(0.,.12,1.-abs(uv.x));float y=px.y;float s1=(n11(x*.09+T*17.)+n11(x*.23-T*26.)*.5-.75)*7.*env2*P.y;float s2=(n11(x*.07-T*13.+9.)+n11(x*.31+T*31.)*.4-.7)*12.*env2*P.y;
  float w=P.x;float cap=smoothstep(1.,.98,abs(uv.x));q.rgb=c*(exp(-abs(y)/(w*2.6))*.55+smoothstep(w,.0,abs(y-s1))*1.6)+vec3(1)*smoothstep(w*.45,0.,abs(y-s1*.6))*1.5+c*smoothstep(1.4,.0,abs(y-s2))*.9;
  float fl=pow(max(0.,sin((px.x/42.-T*5.)*3.14159)),24.);q.rgb+=vec3(1)*fl*smoothstep(w*1.8,0.,abs(y))*1.2;q.rgb*=C.a*cap*smoothstep(1.,.6,abs(uv.y));}
 else if(k==6){ // data core
  vec2 p=uv*2.1;int s=int(P.x+.5);float dg=P.y,fl=P.z,boss=P.w;p*=1.-fl*.05;
  vec3 A=vec3(.45+.2*sin(T*.4),T*(.28+dg*.8),.12);mat3 R=rot(A);vec3 ro=vec3(p,-4.),rd=normalize(vec3(p*.12,1.));vec3 l=ro*R,d=rd*R;float a,b;vec3 n;float h=s==0?.80:s==1?.80:s==2?1.06:1.10;bool H;float ed,eb;
  if(boss>.5){float a2,b2;vec3 n2;bool h1=tet(1.,.50,l,d,a,b,n),h2=tet(-1.,.50,l,d,a2,b2,n2);H=h1||h2;float sg=1.;if(!h1||(h2&&a2<a)){a=a2;b=b2;n=n2;sg=-1.;}ed=tedge(sg,.50,l+d*a);eb=tedge(sg,.50,l+d*b);}
  else{H=hit(s,h,l,d,a,b,n);ed=edge(s,h,l+d*a);eb=edge(s,h,l+d*b);}
  float body=0.;
  if(H){vec3 pa=l+d*a;vec3 N=R*n;float fr=pow(1.-abs(N.z),2.);
   vec3 g=pa*2.7,ip=floor(g),fp=fract(g);float m1=9.,m2=9.;if(dg>.001)for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){vec3 of=vec3(x,y,z);vec3 r=of+h33(ip+of+7.)-fp;float dd=dot(r,r);if(dd<m1){m2=m1;m1=dd;}else m2=min(m2,dd);}
   float cr=sqrt(m2)-sqrt(m1);float wd=.02+dg*.17;float crack=smoothstep(wd,wd*.2,cr)*smoothstep(0.,.12,dg);
   vec3 hot=mix(c,cC,.55);vec3 e=env(reflect(rd,N),c);float li=max(0.,dot(N,normalize(vec3(-.5,-.75,-.45))));
   q.rgb=e*(.14+.9*fr)+c*(.03+.30*li*li+.2*fr);
   vec2 cir=abs(fract(vec2(dot(pa,vec3(1.7,.9,0)),dot(pa,vec3(0,1.1,1.9)))*3.)-.5);q.rgb+=c*smoothstep(.05,.0,min(cir.x,cir.y))*.22*step(.4,h33(floor(pa*3.)).x);
   q.rgb+=hot*crack*(2.2+1.2*sin(T*6.+pa.x*5.));q.rgb+=c*smoothstep(.075,.015,ed)*2.4+vec3(1)*smoothstep(.04,.0,ed)*.9;q.rgb+=c*smoothstep(.09,0.,eb)*.25;
   q.rgb+=mix(c,vec3(1),.35)*fl*.45;q.a=.96;body=1.;}
  // orbit rings
  for(int i=0;i<2;i++){float f=float(i);mat3 Q=rot(vec3(1.18+.18*sin(T*.5+f),.5*f+.2*sin(T*.3),T*.0));vec3 nn=Q[1];vec3 r0=vec3(p,-4.);if(abs(nn.z)<.02)continue;float t2=-dot(nn,r0)/nn.z;vec3 h3=vec3(p,-4.+t2);float rr=length(h3);vec3 lq=h3*Q;float an=atan(lq.z,lq.x);
   float R0=1.52+.24*f;float bd=smoothstep(.030,.008,abs(rr-R0));float seg=step(.18,fract(an*(f<.5?1.9099:3.8197)+T*(f<.5?.35:-.22)));float occ=(body>.5&&t2>4.)?0.:1.;q.rgb+=mix(c,cB,f*.7)*bd*seg*1.15*occ;}
  float lg=length(p);q.rgb+=c*exp(-lg*lg*1.1)*(.07+.32*fl+.16*dg)*(1.-body*.75);q.rgb*=smoothstep(2.1,1.9,lg);q*=C.a;}
 else if(k==7){ // trace sweep
  float w=P.x,f=P.y;float y=abs(uv.y);vec3 rd=vec3(1.,.13,.22);
  float hz=step(.5,fract((px.x+px.y)*.035-T*1.4));float bd=smoothstep(.14,.0,abs(y-.90));
  q.rgb=rd*(1.-f)*((.05+.16*w)*hz*step(y,.9)+bd*(.35+.9*w)*(.6+.4*sin(T*(10.+w*30.))));
  q.rgb+=rd*(1.-f)*smoothstep(.03,.0,abs(abs(uv.x)-(1.-w)))*1.4*step(y,.92);
  q.rgb+=(mix(rd,vec3(1),.65)*exp(-y*3.5)*4.+rd*2.*exp(-y*1.4))*f*P.z;q.rgb*=smoothstep(1.,.97,abs(uv.x));}
 else if(k==8){ // core integrity dial
  float r=length(px);float R=hs.x-8.;float an=atan(px.x,-px.y)/6.28318;an=an<0.?an+1.:an;float d=abs(r-R);float tick=step(.16,fract(an*60.));
  float ln=smoothstep(3.2,2.,d);float on=step(an,P.x),pv=step(P.x-P.y,an)*on;q.rgb=c*ln*tick*(.10+on*.95);q.rgb+=mix(cC,vec3(1),.3)*ln*tick*pv*(.9+.6*sin(T*18.))*1.4;
  q.rgb+=c*smoothstep(1.,0.,abs(r-R-5.5))*.18;}
 else if(k==9){ // Argus: P = look x, look y, open 0..1, hit; seed = damage
  vec2 p=uv*1.32;float r=length(p),R=.86;float op=P.z,dg=K.z;vec3 D=normalize(vec3(P.xy*.95,1.));
  if(r<R){vec3 N=vec3(p,sqrt(R*R-r*r))/R;float an=acos(clamp(dot(N,D),-1.,1.));vec3 X=normalize(cross(vec3(0,1,0),D)),Y=cross(D,X);float th=atan(dot(N,Y),dot(N,X));
   float fr=pow(1.-N.z,2.),pu=.17+.10*P.w+.02*sin(T*2.3),ir=.60;
   float fib=.55+.45*n11(th*14.+2.*n11(an*9.))+.35*n11(th*37.);float band=smoothstep(ir,ir-.05,an)*smoothstep(pu-.02,pu+.05,an);
   vec3 sc=c*(.015+.03*N.z)+c*fr*.75;float vein=smoothstep(.06,.0,abs(n11(th*5.+an*3.)-.5))*smoothstep(.5,1.3,an);sc+=mix(c,vec3(1.,.15,.2),.8)*vein*(.25+dg);
   vec3 iris=mix(mix(cC,vec3(1.,.35,.15),dg),c*c,smoothstep(pu,ir*.8,an))*(fib*fib*.62+.05)*(1.+.9*P.w);iris*=.6+.8*smoothstep(ir,pu,an);iris+=c*smoothstep(.035,.0,abs(an-ir+.03))*1.3;
   vec3 e=mix(sc,iris,band);e=mix(e,vec3(0.),smoothstep(pu+.03,pu-.01,an));e+=vec3(1.,.2,.25)*smoothstep(.05,.0,an)*2.4*op;
   vec3 hl=normalize(vec3(-.45,-.55,.7));e+=vec3(1)*pow(max(0.,dot(N,hl)),70.)*1.4;
   // shutters: two plates that meet in the middle
   float lid=op*.80*sqrt(max(0.,1.-p.x*p.x/(R*R)));float cl=smoothstep(-.012,.012,abs(p.y)-lid);
   vec2 g=vec2(p.x*7.,(abs(p.y)-lid)*9.);vec3 sh=c*(.05+.16*max(0.,dot(N,hl)))+c*fr*.7+c*smoothstep(.06,.0,abs(fract(g.x+floor(g.y)*.5)-.5))*.12+c*smoothstep(.08,.0,abs(fract(g.y)-.5))*.10;
   sh+=mix(c,vec3(1),.4)*smoothstep(.03,.0,abs(abs(p.y)-lid))*1.7;e=mix(e,sh,cl);
   float cr=smoothstep(.05,.0,abs(n11(th*2.6+n11(r*11.)*1.8+3.)-.5))*smoothstep(.25,.8,r)*smoothstep(.05,.6,dg);e+=mix(cC,vec3(1.,.3,.2),.5)*cr*1.6;
   q=vec4(e+mix(c,vec3(1),.4)*P.w*.35,1.)*smoothstep(R,R-.02,r);}
  float a2=atan(p.y,p.x);q.rgb+=c*smoothstep(.02,.004,abs(r-R))*1.5;
  float ls=step(.55,fract(a2*5.7296+T*.12))*smoothstep(.02,.0,abs(r-1.0))+step(.8,fract(a2*2.8648-T*.2))*smoothstep(.035,.02,abs(r-1.12));q.rgb+=c*ls*.9;
  q.rgb+=c*exp(-r*r*1.4)*.10*(1.-q.a);q.rgb*=smoothstep(1.32,1.2,r);q*=C.a;}
 else if(k==10){ // searchlight: P.x = how close it is to catching you
  float r=length(uv)*1.12;float in_=smoothstep(1.,.93,r);vec3 h=mix(c,vec3(1.,.2,.25),P.x);
  float dust=n11(uv.x*9.+T*.7)*n11(uv.y*11.-T*.9);
  q.rgb=h*(in_*(.16+.22*(1.-r)+.16*dust+.25*P.x)+smoothstep(.035,.0,abs(r-.95))*(1.2+P.x*2.)+smoothstep(.12,.0,abs(r-.95))*.25);
  float an=atan(uv.y,uv.x);q.rgb+=h*smoothstep(.02,.0,abs(r-1.05))*step(.5,fract(an*3.8197+T*.4))*.8;
  q.rgb+=h*smoothstep(.04,.0,abs(r-.80+.0))*step(an/6.28318+.5,P.x)*2.;q.rgb*=C.a*smoothstep(1.12,1.08,r);}
 else if(k==11){ // port: P.x = +1 out, -1 in; P.y = armed
  float r=length(uv)*1.1;float an=atan(uv.y,uv.x);float w=.02+.02*P.y;
  for(int i=0;i<3;i++){float f=fract(float(i)/3.-P.x*T*.55);float rr=mix(.32,.98,f);q.rgb+=c*smoothstep(w,.0,abs(r-rr))*sin(f*3.14159)*(.5+1.3*P.y);}
  q.rgb+=c*smoothstep(.05,.02,abs(r-.92))*step(.35,fract(an*.95493+T*.15*P.x))*(.8+P.y);q.rgb+=c*exp(-r*r*5.)*(.15+.5*P.y);q.rgb*=C.a*smoothstep(1.1,1.02,r);}
 else if(k==12){ // Hydra: P = exposed 0..1, hit, damage, beat speed
  vec2 p=uv*1.55;float bt=pow(.5+.5*sin(T*P.w),6.);vec3 ro=vec3(p,-3.);float t=1.6;float ex=P.x;vec3 hp=vec3(0);float d=1.;mat3 R=rot(vec3(.25*sin(T*.5),T*.35,.2));
  float glow=0.;for(int i=0;i<34;i++){hp=vec3(ro.xy,ro.z+t)*R;float a=length(hp-vec3(0,.10,0))-.62-.05*bt;float b=length(hp-vec3(.42,-.34,.1))-.30-.05*bt,c1=length(hp-vec3(-.40,-.30,-.12))-.33-.03*bt,e1=length(hp-vec3(.02,.62,.0))-.26;
   float k2=.22,h;h=clamp(.5+.5*(b-a)/k2,0.,1.);d=mix(b,a,h)-k2*h*(1.-h);h=clamp(.5+.5*(c1-d)/k2,0.,1.);d=mix(c1,d,h)-k2*h*(1.-h);h=clamp(.5+.5*(e1-d)/k2,0.,1.);d=mix(e1,d,h)-k2*h*(1.-h);
   vec3 s=sin(hp*7.+T*.3);d+=.035*(s.x*s.y+s.y*s.z+s.z*s.x);glow+=exp(-abs(d)*9.)*.03;if(d<.004||t>4.6)break;t+=d*.75;}
  vec3 fl=vec3(1.,.16,.34);vec3 body=mix(c,fl,ex);
  if(d<.02){float w=abs(sin(hp.x*9.+2.*sin(hp.y*6.))*sin(hp.y*8.+2.*sin(hp.z*7.))*sin(hp.z*9.));float vn=smoothstep(.10,.0,w);float rim=smoothstep(.20,.62,length(hp.xy-hp.xy*.2)+.0);
   float dp=clamp((t-1.9)/1.4,0.,1.);float sh=1.-dp;
   q.rgb=body*(.05+.34*sh*sh)+body*vn*(.35+1.5*ex+.7*bt)+vec3(1)*vn*bt*ex*.5+body*pow(dp,2.)*1.1;
   // scales while the body is alive
   vec2 g=vec2(atan(hp.z,hp.x)*3.2,hp.y*6.);g.x+=step(1.,mod(g.y,2.))*.5;vec2 f=fract(g)-.5;float sc=smoothstep(.36,.5,length(f*vec2(1.,.9)));q.rgb=mix(q.rgb,c*(.05+.30*sh*sh)*(1.-sc*.8)+c*sc*.38*sh,(1.-ex)*.85);
   float cr=smoothstep(.07,.0,abs(n11(hp.x*4.+n11(hp.y*6.)*2.+9.)-.5))*smoothstep(.02,.5,P.z);q.rgb+=cC*cr*1.3;q.rgb+=mix(body,vec3(1),.4)*P.y*.5;q.a=1.;}
  q.rgb+=body*glow*(.5+.7*ex)*(1.+bt*.6);q.rgb*=smoothstep(1.55,1.3,length(p));q*=C.a;}
 else if(k==13){ // Midas: P = open 0..1, hit, damage, wheel angle
  vec2 p=uv*1.3;float r=length(p),an=atan(p.y,p.x),op=P.x;float px1=fwidth(r)*1.5;
  // what is inside: molten gold
  vec2 mp=p*2.6;mp+=.55*sin(mp.yx*1.7+vec2(T*.7,-T*.5));mp+=.40*sin(mp.yx*3.1+vec2(-T*.9,T*.8));float mg=.5+.5*sin(mp.x*1.9+mp.y*2.3+T*.6),mv=smoothstep(.72,1.,mg)+.5*smoothstep(.10,.0,abs(mg-.4));vec3 melt=(c*vec3(.75,.42,.25)*(.55+.5*mg)+vec3(1.,.72,.28)*mv*.75)*(1.35-.9*r)*(1.+P.y);
  float in_=smoothstep(.80,.79,r);q=vec4(melt*in_*op,in_);
  // the door: two half discs that slide apart
  float sl=op*.62;vec2 dp=p;dp.x-=sign(p.x)*sl;float side=step(0.,dp.x*sign(p.x));float dr=length(dp),da=atan(dp.y,dp.x);float door=smoothstep(.79,.78,dr)*side*in_;
  float li=.5+.5*dot(normalize(dp+1e-3),vec2(-.55,-.83));vec3 g=c*(.07+.13*li)+c*.05*sin(dr*150.);
  g+=c*smoothstep(.025,.0,abs(dr-.70))*(.5+1.2*li)+c*smoothstep(.02,.0,abs(dr-.50))*(.4+.9*li);
  float bl=abs(fract(da*1.90986)-.5);g+=c*smoothstep(.10,.06,length(vec2(bl*.33*dr/.6*1.6,dr-.60))*1.6)*(.4+1.1*li);
  // wheel
  float wa=an+P.w;vec2 w=vec2(cos(wa),sin(wa))*r;float sp=min(min(abs(w.y),abs(dot(w,vec2(.866,.5)))),abs(dot(w,vec2(.866,-.5))));float wl=min(max(sp-.028,r-.40),abs(r-.33)-.034);wl=min(wl,r-.11);
  g=mix(g,c*(.25+.75*li)+vec3(1)*smoothstep(.02,.0,abs(wl))*.55,smoothstep(.01,-.01,wl)*(1.-op));
  g+=vec3(1.,.95,.7)*smoothstep(.02,.0,abs(p.x))*op*3.*(1.-op);
  float cr=smoothstep(.05,.0,abs(n11(da*2.2+n11(dr*9.)*2.+3.)-.5))*smoothstep(.05,.7,P.z)*smoothstep(.1,.5,dr);g+=vec3(1.,.55,.2)*cr*1.5;g+=mix(c,vec3(1),.4)*P.y*.4;
  q=mix(q,vec4(g,1.),door);
  // frame with bolts that pull back
  float fr=smoothstep(.79,.80,r)*smoothstep(1.02,1.01,r);float seg=abs(fract(an*1.27324+.5)-.5);vec3 f=c*(.06+.12*(.5+.5*dot(p/r,vec2(-.55,-.83))));f+=c*smoothstep(.02,.0,abs(r-.81))*1.6+c*smoothstep(.02,.0,abs(r-1.))*1.3;
  f+=mix(c,vec3(1),.3)*smoothstep(.13,.10,seg)*smoothstep(.055,.04,abs(r-.905-.05*op))*.9;q=mix(q,vec4(f,1.),fr);
  q.rgb+=c*exp(-r*r*1.3)*(.05+.5*op)*(1.-q.a)+c*exp(-abs(r-1.)*7.)*.16*(1.+2.*op)*step(1.,r);q.rgb*=smoothstep(1.3,1.18,r);q*=C.a;}
 else if(k==14){ // Zero: P = heat 0..1, hit, damage
  vec2 p=uv*1.75;float ht=P.x;vec3 ro=vec3(p,-3.4);float t=1.5,d=1.,gl2=0.;mat3 R=rot(vec3(.3*sin(T*.4),T*(.22+ht*.9),.25*cos(T*.3)));vec3 hp=vec3(0);float len=mix(1.46,1.12,ht);
  for(int i=0;i<40;i++){hp=vec3(ro.xy,ro.z+t)*R;d=star(hp,len);gl2+=exp(-max(d,0.)*7.)*.018;if(d<.003||t>5.4)break;t+=d*.8;}
  vec3 hot=mix(vec3(1.,.26,.05),vec3(1.,.44,.10),ht),ic=c*vec3(.75,.95,1.1);float l2=length(p);
  if(d<.012){vec2 e=vec2(.004,-.004);vec3 n=normalize(e.xyy*star(hp+e.xyy,len)+e.yyx*star(hp+e.yyx,len)+e.yxy*star(hp+e.yxy,len)+e.xxx*star(hp+e.xxx,len));vec3 N=R*n;float r3=length(hp);
   // where two facets meet, the light catches
   vec3 n2=normalize(e.xyy*star(hp+e.xyy*7.,len)+e.yyx*star(hp+e.yyx*7.,len)+e.yxy*star(hp+e.yxy*7.,len)+e.xxx*star(hp+e.xxx*7.,len));float ed=smoothstep(.02,.35,length(n-n2));
   float fre=pow(1.-abs(N.z),3.);float li=max(0.,dot(N,normalize(vec3(-.5,-.75,-.45))));
   q.rgb=ic*(.03+.20*li*li)+ic*ic*.10*smoothstep(1.4,.3,r3)+ic*fre*.55+vec3(1)*pow(li,22.)*.5+mix(ic,vec3(1),.35)*ed*.75*(1.-.4*ht);
   float in2=exp(-r3*r3*mix(4.2,1.5,ht));q.rgb*=1.-.8*min(1.,ht*1.6)*in2;q.rgb+=hot*in2*(.10+.95*ht)*(.55+.75*max(0.,N.z*-1.))*(1.+.12*sin(T*9.));
   float cr=smoothstep(.06,.0,abs(n11(hp.x*5.+n11(hp.y*6.+hp.z*5.)*2.4+7.)-.5));q.rgb+=mix(ic,hot,min(1.,ht*2.))*cr*(ht*.8+P.z*.6);q.rgb+=mix(ic,vec3(1),.5)*P.y*.4;q.a=.97;}
  q.rgb+=mix(ic,hot,ht)*gl2*(.35+.7*ht);
  q.rgb*=smoothstep(1.75,1.6,l2);q*=C.a;}
 else if(k==15){ // frost over the board: P.x = how far it has crept in, P.y = frozen
  vec2 e=abs(uv);float d=max(e.x,e.y);float ns=n11(uv.x*7.+3.*n11(uv.y*9.))*.5+n11(uv.y*13.+2.*n11(uv.x*17.))*.35+n11((uv.x-uv.y)*41.)*.25;float edge2=1.05-P.x*.62+ns*.42-.2;
  float f=smoothstep(edge2,edge2+.22,d);float vein=smoothstep(.09,.0,abs(ns-.52))*smoothstep(edge2-.12,edge2+.1,d);q.rgb=c*(f*.26+vein*.5+P.y*.10)+vec3(1)*vein*f*.3;q.a=f*.18;q*=C.a*smoothstep(1.,.985,d);}
 o=vec4(max(q.rgb,0.),q.a);}`;
const FS_DOWN=COMMON+`in vec2 v;out vec4 o;uniform sampler2D s;uniform vec3 p;void main(){vec2 e=p.xy;vec3 a=texture(s,v+e*vec2(-1,-1)).rgb,b=texture(s,v+e*vec2(1,-1)).rgb,c=texture(s,v+e*vec2(-1,1)).rgb,d=texture(s,v+e*vec2(1,1)).rgb;vec3 m=(a+b+c+d)*.25;
 if(p.z>0.){float l=max(m.r,max(m.g,m.b));m*=smoothstep(.38,1.2,l);m=min(m,vec3(7.));}o=vec4(m,1);}`;
const FS_UP=COMMON+`in vec2 v;out vec4 o;uniform sampler2D s;uniform vec3 p;void main(){vec2 e=p.xy;vec3 m=texture(s,v).rgb*4.;m+=(texture(s,v+vec2(e.x,0)).rgb+texture(s,v-vec2(e.x,0)).rgb+texture(s,v+vec2(0,e.y)).rgb+texture(s,v-vec2(0,e.y)).rgb)*2.;m+=texture(s,v+e).rgb+texture(s,v-e).rgb+texture(s,v+vec2(e.x,-e.y)).rgb+texture(s,v+vec2(-e.x,e.y)).rgb;o=vec4(m/16.*p.z,1);}`;
const FS_POST=COMMON+NOISE+`in vec2 v;out vec4 o;uniform sampler2D s,b;uniform vec2 res;uniform vec4 w[4];uniform vec4 fx;// ca, flash, time, desat
uniform vec3 fc;
vec3 tm(vec3 x){x*=.92;return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){vec2 px=vec2(v.x,1.-v.y)*res,off=vec2(0);float ca=fx.x;for(int i=0;i<4;i++){if(w[i].w<=0.)continue;vec2 d=px-w[i].xy;float r=length(d);float k=(r-w[i].z)/34.;float f=exp(-k*k)*w[i].w;off-=d/max(r,1.)*f*15.;ca+=f*1.2;}
 vec2 q=(px+off)/res;q.y=1.-q.y;vec2 c=(q-.5);vec2 e=c*(.0016+.007*ca)*(.4+dot(c,c)*3.);
 vec3 a=vec3(texture(s,q+e).r,texture(s,q).g,texture(s,q-e).b);vec3 g=vec3(texture(b,q+e*1.5).r,texture(b,q).g,texture(b,q-e*1.5).b);
 vec3 col=a+g*.60;float L=dot(col,vec3(.3,.6,.1));col=mix(col,vec3(L)*vec3(1.,.55,.6),fx.w);
 col*=1.-.55*smoothstep(.35,.95,length(c*vec2(.95,1.05)));col+=fc*fx.y;col=tm(col);col+=(h21(px+fract(fx.z)*91.)-.5)*.022;o=vec4(pow(col,vec3(.94)),1);}`;

// ---------- renderer ----------
const cv=document.getElementById('gl'),tx=document.getElementById('tx');export const c2=tx.getContext('2d');
const gl=cv.getContext('webgl2',{antialias:false,alpha:false,powerPreference:'high-performance'});
const hdr=gl&&(gl.getExtension('EXT_color_buffer_float')||gl.getExtension('EXT_color_buffer_half_float'));
function prog(vs,fs){const p=gl.createProgram();for(const[t,s]of[[gl.VERTEX_SHADER,vs],[gl.FRAGMENT_SHADER,fs]]){const h=gl.createShader(t);gl.shaderSource(h,s);gl.compileShader(h);if(!gl.getShaderParameter(h,gl.COMPILE_STATUS))throw new Error(gl.getShaderInfoLog(h));gl.attachShader(p,h)}
 gl.linkProgram(p);if(!gl.getProgramParameter(p,gl.LINK_STATUS))throw new Error(gl.getProgramInfoLog(p));const u={},n=gl.getProgramParameter(p,gl.ACTIVE_UNIFORMS);for(let i=0;i<n;i++){const a=gl.getActiveUniform(p,i).name.replace('[0]','');u[a]=gl.getUniformLocation(p,a)}return{p,u}}
const PR={bg:prog(VS_FS,FS_BG),in:prog(VS_I,FS_I),dn:prog(VS_FS,FS_DOWN),up:prog(VS_FS,FS_UP),post:prog(VS_FS,FS_POST)};
const MAXI=1600,ST=16,buf=new Float32Array(MAXI*ST);let ni=0;
const vaoE=gl.createVertexArray(),vao=gl.createVertexArray(),vb=gl.createBuffer();gl.bindVertexArray(vao);gl.bindBuffer(gl.ARRAY_BUFFER,vb);gl.bufferData(gl.ARRAY_BUFFER,buf.byteLength,gl.DYNAMIC_DRAW);
for(let i=0;i<4;i++){gl.enableVertexAttribArray(i);gl.vertexAttribPointer(i,4,gl.FLOAT,false,64,i*16);gl.vertexAttribDivisor(i,1)}
let W=0,H=0,DPR=1,RT=null,MIP=[];
function tex(w,h){const t=gl.createTexture();gl.bindTexture(gl.TEXTURE_2D,t);gl.texImage2D(gl.TEXTURE_2D,0,hdr?gl.RGBA16F:gl.RGBA8,w,h,0,gl.RGBA,hdr?gl.HALF_FLOAT:gl.UNSIGNED_BYTE,null);for(const[k,x]of[[gl.TEXTURE_MIN_FILTER,gl.LINEAR],[gl.TEXTURE_MAG_FILTER,gl.LINEAR],[gl.TEXTURE_WRAP_S,gl.CLAMP_TO_EDGE],[gl.TEXTURE_WRAP_T,gl.CLAMP_TO_EDGE]])gl.texParameteri(gl.TEXTURE_2D,k,x);
 const f=gl.createFramebuffer();gl.bindFramebuffer(gl.FRAMEBUFFER,f);gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.COLOR_ATTACHMENT0,gl.TEXTURE_2D,t,0);return{t,f,w,h}}
function free(r){if(r){gl.deleteTexture(r.t);gl.deleteFramebuffer(r.f)}}
// the canvas always matches the screen pixel for pixel; only the scene behind it can step down on a slow GPU
let quality=1;
function alloc(){free(RT);MIP.forEach(free);RT=tex(Math.round(cv.width*quality),Math.round(cv.height*quality));MIP=[];let w=RT.w,h=RT.h;for(let i=0;i<5||h>54;i++){w=Math.max(2,w>>1);h=Math.max(2,h>>1);MIP.push(tex(w,h))}}
export function resize(){W=view.W=innerWidth;H=view.H=innerHeight;DPR=Math.min(devicePixelRatio||1,3);cv.width=Math.round(W*DPR);cv.height=Math.round(H*DPR);alloc();
 const d=DPR;tx.width=W*d;tx.height=H*d;c2.setTransform(d,0,0,d,0,0)}
export function put(x,y,hw,hh,rot,kind,seed,c,a,p0=0,p1=0,p2=0,p3=0){if(ni>=MAXI)return;buf.set([x,y,hw,hh,rot,kind,seed,0,c[0],c[1],c[2],a,p0,p1,p2,p3],ni++*ST)}
function pass(p,dst,src,x,y,z,add){gl.bindFramebuffer(gl.FRAMEBUFFER,dst.f);gl.viewport(0,0,dst.w,dst.h);gl.useProgram(p.p);gl.bindTexture(gl.TEXTURE_2D,src.t);gl.uniform1i(p.u.s,0);gl.uniform3f(p.u.p,x,y,z);if(add){gl.enable(gl.BLEND);gl.blendFunc(gl.ONE,gl.ONE)}else gl.disable(gl.BLEND);gl.drawArrays(gl.TRIANGLES,0,3)}
// palette (Classic): identical to NeonTheme
export const PAL={bg:[.02,.02,.05],a:[.20,.95,1],b:[1,.20,.80],c:[1,.80,.25],red:[1,.12,.20],worm:[.45,1,.30],dim:[.45,.25,.85]};
export const mix=(a,b,t)=>a.map((v,i)=>v+(b[i]-v)*t);
/** Draws one frame from everything that was put() since `begin()`. */
export function begin(){ni=0}
export function render(f){const{vp,board,cA,cB,cC,A,time,camZ,warp,fever,danger,seed,shake,wv,ca,flash,flashC,desat}=f;
 gl.bindVertexArray(vaoE);gl.disable(gl.BLEND);gl.bindFramebuffer(gl.FRAMEBUFFER,RT.f);gl.viewport(0,0,RT.w,RT.h);let p=PR.bg;gl.useProgram(p.p);const u=p.u;gl.uniform2f(u.res,W,H);gl.uniform4f(u.vp,...vp,0);
 gl.uniform4f(u.board,...board);gl.uniform3fv(u.cA,cA);gl.uniform3fv(u.cB,cB);gl.uniform3fv(u.cC,cC);gl.uniform3fv(u.cBG,PAL.bg);gl.uniform4f(u.t,time,camZ,warp,fever);gl.uniform2f(u.dm,danger,seed);gl.drawArrays(gl.TRIANGLES,0,3);
 gl.bindVertexArray(vao);gl.bindBuffer(gl.ARRAY_BUFFER,vb);gl.bufferSubData(gl.ARRAY_BUFFER,0,buf,0,ni*ST);p=PR.in;gl.useProgram(p.p);gl.enable(gl.BLEND);gl.blendFunc(gl.ONE,gl.ONE_MINUS_SRC_ALPHA);gl.uniform2f(p.u.res,W,H);gl.uniform2f(p.u.shake,...shake);gl.uniform1f(p.u.T,time);gl.uniform3fv(p.u.cA,A);gl.uniform3fv(p.u.cB,PAL.b);gl.uniform3fv(p.u.cC,PAL.c);gl.drawArraysInstanced(gl.TRIANGLE_STRIP,0,4,ni);
 gl.bindVertexArray(vaoE);gl.activeTexture(gl.TEXTURE0);let src=RT;MIP.forEach((m,i)=>{pass(PR.dn,m,src,.5/src.w*1.5,.5/src.h*1.5,i?0:1,false);src=m});for(let i=MIP.length-1;i>0;i--)pass(PR.up,MIP[i-1],MIP[i],1/MIP[i].w,1/MIP[i].h,.85,true);
 gl.disable(gl.BLEND);gl.bindFramebuffer(gl.FRAMEBUFFER,null);gl.viewport(0,0,cv.width,cv.height);p=PR.post;gl.useProgram(p.p);gl.bindTexture(gl.TEXTURE_2D,RT.t);gl.activeTexture(gl.TEXTURE1);gl.bindTexture(gl.TEXTURE_2D,MIP[0].t);gl.activeTexture(gl.TEXTURE0);gl.uniform1i(p.u.s,0);gl.uniform1i(p.u.b,1);gl.uniform2f(p.u.res,W,H);gl.uniform4fv(p.u.w,wv);gl.uniform4f(p.u.fx,calm?ca*.2:ca,calm?flash*.3:flash,time,desat);gl.uniform3fv(p.u.fc,flashC);gl.drawArrays(gl.TRIANGLES,0,3)}
// Full resolution first. If frames come late, step the scene down; if that does not help, the
// screen itself is capped (low power mode) and full resolution comes back for good.
let pc=0,ps=0,was=0,settled=false;
export function pace(dt){if(settled)return;pc++;ps+=dt;if(pc<45)return;const avg=ps/pc;pc=ps=0;
 if(was){if(avg>was*.93){quality=Math.min(1,quality/.82);was=0;settled=true;alloc();return}was=0}
 if(avg>.0188&&quality>.5){was=avg;quality*=.82;alloc()}}
