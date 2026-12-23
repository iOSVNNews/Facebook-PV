import sys,os; sys.path.insert(0,'/tmp/gem'); os.chdir('/tmp/gem')
from full import *
R='/home/claude/facebook-pv/resources/bundle/'; C=176
def one(raw,e): subprocess.check_call([sys.executable,'-I','fin2.py',raw,'one.png','264','264',str(e)]); return Image.open('one.png').convert('RGBA')
def sheet(get,name):
    S=Image.new('RGBA',(4*C,4*C))
    for i in range(16): S.alpha_composite(get(i).resize((C,C),Image.LANCZOS),(i%4*C,i//4*C))
    S.save(R+f'turn_11_{name}.webp',quality=86,alpha_quality=92,method=6)
def glasses(l):                 # with their own shadow, which travels with them
    a=l.getchannel('A').filter(ImageFilter.GaussianBlur(4)); d=Image.new('RGBA',l.size,(60,12,0,0)); d.putalpha(a.point(lambda v:int(v*.55))); o=Image.new('RGBA',l.size); o.paste(d,(0,6),d); o.alpha_composite(l); return o
N=['disc','haha_e']
stack(N,K).save(R+'face_11_haha_base@3x.png',optimize=True); glasses(K('haha_d')).save(R+'face_11_haha_top@3x.png',optimize=True)
sheet(lambda i: stack(N,lambda n:one(f'fr/F_{n}_{i:02d}.raw',1.75 if n=='disc' else 1.5)),'haha'); sheet(lambda i: glasses(one(f'fr/F_haha_d_{i:02d}.raw',1.5)),'haha_top')
# the flick, as the phone will play it
b=Image.open(R+'turn_11_haha.webp').convert('RGBA'); t=Image.open(R+'turn_11_haha_top.webp').convert('RGBA'); p=Image.open(R+'face_11_haha_part@3x.png').convert('RGBA').resize((C,C),Image.LANCZOS)
import numpy as np
KT=[0,.34,.42,.48,.80,.88,.92,.96,1]; KY=[0,0,-.255,-.205,-.205,0,-.03,0,0]; KR=[0,0,-.20,-.07,-.07,.03,-.02,0,0]
gif=[]; NF=42
for k in range(NF):
    u=k/NF; i=int(k*81/150)%16; box=(i%4*C,i//4*C,i%4*C+C,i//4*C+C); P=40; o=Image.new('RGBA',(C+2*P,C+2*P),(24,24,28,255)); o.alpha_composite(b.crop(box),(P,P)); o.alpha_composite(p,(P,P))
    y=np.interp(u,KT,KY)*C; r=np.interp(u,KT,KR); g=Image.new('RGBA',o.size); g.alpha_composite(t.crop(box),(P,P)); g=g.rotate(-np.degrees(r),Image.BICUBIC,center=(P+C/2,P+C*.42),translate=(0,int(round(y)))); o.alpha_composite(g); gif.append(o.convert('RGB'))
gif[0].save('Hat-kinh.gif',save_all=True,append_images=gif[1:],duration=81,loop=0)
S=Image.new('RGB',(4*(C+80),C+80)); [S.paste(gif[int(q*NF)],(n*(C+80),0)) for n,q in enumerate((.1,.43,.6,.89))]; S.save('s15.png')
