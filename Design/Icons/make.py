import json,os,subprocess,shutil,sys
from concurrent.futures import ThreadPoolExecutor
D=os.path.dirname(os.path.abspath(__file__)); X='/Volumes/NVMe/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool'
def svg(b,defs=''): return f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024"><defs>{defs}</defs>{b}</svg>'
def grad(a,b,y1=0,y2=1024): return f'<linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" y1="{y1}" x2="0" y2="{y2}"><stop offset="0" stop-color="{a}"/><stop offset="1" stop-color="{b}"/></linearGradient>'
def rr(x,y,w,h,r,f='url(#g)'): return f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{r}" fill="{f}"/>'
def face(cx,cy,s=1,c='#0B4FB3'):   # Cove's own face: eyes 280 apart, smile below
    e=lambda x: rr(cx+(x-34)*s,cy-74*s,68*s,148*s,34*s,c)
    return e(-140)+e(140)+f'<path fill="none" stroke="{c}" stroke-width="{30*s}" stroke-linecap="round" d="M{cx-70*s} {cy+124*s}c{38.5*s} {35*s} {101.5*s} {35*s} {140*s} 0"/>'
blue=svg(rr(0,0,1024,1024,0),grad('#1E86FA','#8CC4FF')); white=grad('#F1F8FF','#ffffff',300,800)
def tile(x,y,s,f): return rr(x,y,s,s,s*.25,f)
icons={
# top layer first
'1':[svg(face(512,628,.92)),svg(rr(132,470,760,390,150),white),blue],
'2':[svg(face(512,452,.72)),svg(rr(332,290,360,360,92),grad('#F1F8FF','#ffffff',290,650)),svg(tile(150,452,166,'#D6EAFF')+tile(708,452,166,'#D6EAFF')),svg(rr(96,690,832,96,48,'#fff')),blue],
'3':[svg(face(512,512,.62)),svg(rr(357,367,310,310,80),grad('#F1F8FF','#ffffff',367,677)),svg(rr(212,452,126,225,46,'#CFE6FF')+rr(686,452,126,225,46,'#CFE6FF')+rr(110,552,84,125,34,'#A9D2FF')+rr(830,552,84,125,34,'#A9D2FF')),blue],
'4':[svg(face(512,742,.8)),svg('<path fill="url(#g)" d="M0 560H190C262 560 270 610 330 610H694C754 610 762 560 834 560H1024V1024H0Z"/>',grad('#F1F8FF','#ffffff',560,900)),svg(tile(150,270,200,'#ffffff')+tile(412,270,200,'#D6EAFF')+tile(674,270,200,'#ffffff')),blue],
'5':[svg(face(512,628,.92,'#ffffff')),svg(rr(132,470,760,390,150),grad('#1E86FA','#6DB3FF',470,860)),svg(rr(0,0,1024,1024,0),grad('#ffffff','#DCEBFB'))],
'6':[svg(face(512,628,.92,'#BFE0FF')),svg(rr(132,470,760,390,150),grad('#2F6FC4','#1B4688',470,860)),svg(rr(0,0,1024,1024,0),grad('#0A1730','#1A3E77'))],
}
def make(n):
    f=f'{D}/{n}.icon'; shutil.rmtree(f,ignore_errors=True); os.makedirs(f+'/Assets'); groups=[]
    for i,s in enumerate(icons[n]):
        open(f'{f}/Assets/l{i}.svg','w').write(s)
        groups.append({"layers":[{"image-name":f"l{i}.svg","name":f"l{i}"}],"shadow":{"kind":"neutral","opacity":.35},"translucency":{"enabled":False,"value":.5}})
    json.dump({"fill":{"automatic-gradient":"srgb:0.10000,0.50000,0.98000,1.00000"},"groups":groups,"supported-platforms":{"squares":["macOS"]}},open(f+'/icon.json','w'))
    r=subprocess.run([X,f,'--export-image','--output-file',f'{D}/{n}.png','--platform','macOS','--rendition','Default','--width','512','--height','512','--scale','1'],capture_output=True,text=True)
    if r.returncode: print(n,r.stderr[-200:],r.stdout[-200:])
with ThreadPoolExecutor(3) as e: list(e.map(make,icons))
