// Draws icon.png: a terminal window melting into slime. Shapes are measured on
// a 1024-pixel square and drawn at twice that. Needs Node and ImageMagick 7:
//   node images/ectoplasm/draw.mjs
const N=2048,Z=N/1024;
import {execFileSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';
const circ=(x,y,r)=>(px,py)=>Math.hypot(px-x,py-y)-r;
const cap=(ax,ay,bx,by,r)=>(px,py)=>{const dx=bx-ax,dy=by-ay;let t=((px-ax)*dx+(py-ay)*dy)/(dx*dx+dy*dy||1);t=Math.max(0,Math.min(1,t));return Math.hypot(px-ax-t*dx,py-ay-t*dy)-r};
const rrect=(cx,cy,hw,hh,r)=>(px,py)=>{const qx=Math.abs(px-cx)-hw+r,qy=Math.abs(py-cy)-hh+r;return Math.hypot(Math.max(qx,0),Math.max(qy,0))+Math.min(Math.max(qx,qy),0)-r};
const smin=(a,b,k)=>{const h=Math.max(k-Math.abs(a-b),0)/k;return Math.min(a,b)-h*h*h*k/6};
const goo=(fs,k)=>(x,y)=>fs.reduce((d,f)=>d===null?f(x,y):smin(d,f(x,y),k),null);
const stops=[[0,[40,240,232]],[.3,[52,180,255]],[.55,[88,92,255]],[.8,[160,62,255]],[1,[226,84,250]]];
const col=t=>{t=Math.max(0,Math.min(1,t));for(let i=1;i<stops.length;i++)if(t<=stops[i][0]){const[a,A]=stops[i-1],[b,B]=stops[i],u=(t-a)/(b-a);return A.map((v,j)=>v+(B[j]-v)*u)}return stops.at(-1)[1]};
const clamp=v=>Math.max(0,Math.min(1,v));
function render(name,{body,inner,drops,text}){
  const buf=Buffer.alloc(N*N*3);
  for(let y=0;y<N;y++)for(let x=0;x<N;x++){
    const px=(x+.5)/Z,py=(y+.5)/Z,o=body(px,py),i=inner(px,py);
    let ring=Math.max(o,-i); for(const d of drops)ring=Math.min(ring,d(px,py));
    const c=col(((px-200)*.85+(py-200)*.5)/(624*1.2));
    const a=clamp(.5-ring*Z), g=ring>0?.42*Math.exp(-ring/26)+.16*Math.exp(-ring/75):0;
    const tx=clamp(.5-text(px,py)*Z);
    for(let k=0;k<3;k++){let v=c[k]*Math.max(a,g*(1-a)+a); v=v*(1-tx)+255*tx; buf[(y*N+x)*3+k]=v}
  }
  execFileSync('magick',['-size',`${N}x${N}`,'-depth','8','rgb:-','-strip',name],{input:buf});
}
const prompt=(cx,cy,s,w)=>{const a=cap(cx-s*1.05,cy-s*.62,cx-s*.3,cy,w),b=cap(cx-s*1.05,cy+s*.62,cx-s*.3,cy,w),u=cap(cx+s*.12,cy+s*.62,cx+s*1.0,cy+s*.62,w);return(x,y)=>Math.min(a(x,y),b(x,y),u(x,y))};
{const f=[rrect(512,425,290,200,70),cap(300,600,300,705,42),cap(420,600,420,655,36),cap(565,600,565,765,44),cap(715,600,715,680,40)];
 const body=goo(f,95),win=rrect(512,425,232,142,34);
 render(fileURLToPath(new URL('icon.png',import.meta.url)),{body,inner:win,drops:[circ(565,858,23),circ(300,790,16)],text:prompt(512,425,118,21)})}
