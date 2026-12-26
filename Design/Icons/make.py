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
light=svg(rr(0,0,1024,1024,0),grad('#ffffff','#DCEBFB'))
def arch(x,y,w,h,r,f): return rr(x,y,w,h,r,f)
icons.update({
# 1 + 3: icons grow out of the Dock behind the face
'7':[svg(face(512,680,.8)),svg(rr(122,540,780,330,135),grad('#F1F8FF','#ffffff',540,870)),svg(rr(212,390,170,300,48,'#CFE6FF')+rr(642,390,170,300,48,'#CFE6FF')),svg(rr(402,270,220,400,60,'#E6F2FF')),blue],
# 3 + 5: growing icons in blue on white
'8':[svg(face(512,500,.78,'#ffffff')),svg(rr(322,310,380,380,98),grad('#1E86FA','#6DB3FF',310,690)),svg(rr(136,470,160,220,50,'#8CC4FF')+rr(728,470,160,220,50,'#8CC4FF')),light],
# 3, fewer and larger, so that it still reads when small
'9':[svg(face(512,500,.78)),svg(rr(322,310,380,380,98),grad('#F1F8FF','#ffffff',310,690)),svg(rr(136,470,160,220,50,'#CFE6FF')+rr(728,470,160,220,50,'#CFE6FF')),blue],
# 1, coming up from the lower edge as a hidden Dock does
'10':[svg(face(512,770,1.0)),svg(rr(112,560,800,700,170),grad('#F1F8FF','#ffffff',560,1024)),blue],
# 5, one icon grows out of the Dock
'11':[svg(face(512,500,.78)),svg(rr(322,310,380,380,98),grad('#ffffff','#EAF4FF',310,690)),svg(rr(172,560,130,130,36,'#CFE6FF')+rr(722,560,130,130,36,'#CFE6FF')),svg(rr(112,500,800,250,100),grad('#1E86FA','#6DB3FF',500,750)),light],
# 1, winking
'12':[svg(rr(349.3,559.9,62.6,136.2,31.3,'#0B4FB3')+'<path fill="none" stroke="#0B4FB3" stroke-width="30" stroke-linecap="round" d="M592 640c26 -34 72 -34 98 0"/><path fill="none" stroke="#0B4FB3" stroke-width="27.6" stroke-linecap="round" d="M447.6 742c35.4 32.2 93.4 32.2 128.8 0"/>'),svg(rr(132,470,760,390,150),white),blue],
})
only=sys.argv[1:] or list(icons)
def make(n):
    f=f'{D}/{n}.icon'; shutil.rmtree(f,ignore_errors=True); os.makedirs(f+'/Assets'); groups=[]
    for i,s in enumerate(icons[n]):
        open(f'{f}/Assets/l{i}.svg','w').write(s)
        groups.append({"layers":[{"image-name":f"l{i}.svg","name":f"l{i}"}],"shadow":{"kind":"neutral","opacity":.35},"translucency":{"enabled":False,"value":.5}})
    json.dump({"fill":{"automatic-gradient":"srgb:0.10000,0.50000,0.98000,1.00000"},"groups":groups,"supported-platforms":{"squares":["macOS"]}},open(f+'/icon.json','w'))
    r=subprocess.run([X,f,'--export-image','--output-file',f'{D}/{n}.png','--platform','macOS','--rendition','Default','--width','512','--height','512','--scale','1'],capture_output=True,text=True)
    if r.returncode: print(n,r.stderr[-200:],r.stdout[-200:])
with ThreadPoolExecutor(3) as e: list(e.map(make,only))
