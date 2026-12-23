import sys,glob,os; sys.path.insert(0,'/tmp/gem'); os.chdir('/tmp/gem')
import numpy as np
from full import *
R='/home/claude/facebook-pv/resources/bundle/'; C=176; exec(open('plan.py').read())
ex=lambda n: 1.75 if ('disc' in n or n in('like_h','like_c','care_h','angry_h')) else 1.5
def one(raw,e,out='one.png'): subprocess.check_call([sys.executable,'-I','fin2.py',raw,out,'264','264',str(e)]); return Image.open(out).convert('RGBA')
for n in ('like_h','like_c','haha_d'): one(f'k_{n}.raw',ex(n),f'k_{n}.png')
for f in glob.glob(R+'face_gem*')+glob.glob(R+'turn_gem*')+glob.glob(R+'face_11_*')+glob.glob(R+'turn_11_*'): os.remove(f)
cache={}
def fr(n,i):
    if (n,i) not in cache: cache[n,i]=one(f'fr/F_{n}_{i:02d}.raw',ex(n))
    return cache[n,i]
for f in F:
    still(f).save(R+f'face_11_{f}_base@3x.png',optimize=True); moving(f).save(R+f'face_11_{f}_part@3x.png',optimize=True)
    if f=='love': open(R+'turn_11_love.webp','wb').write(open('/tmp/v45/Payload/Facebook.app/FacebookPV.bundle/turn_gem1_love.webp','rb').read()); continue
    S=Image.new('RGBA',(4*C,4*C))
    for i in range(16): S.alpha_composite(stack(LAY[f][0],lambda n:fr(n,i)).resize((C,C),Image.LANCZOS),(i%4*C,i//4*C))
    S.save(R+f'turn_11_{f}.webp',quality=86,alpha_quality=92,method=6)
st=Image.open(R+'face_spark@3x.png').convert('RGBA'); SP=((.24,.24,.34),(.76,.36,.24),(.44,.70,.20),(.66,.58,.17)); gif=[]
pics=[(Image.open(R+f'turn_11_{f}.webp').convert('RGBA'),Image.open(R+f'face_11_{f}_part@3x.png').convert('RGBA').resize((C,C),Image.LANCZOS)) for f in F]
for t in range(48):
    sh=Image.new('RGBA',(7*180+10,192),(24,24,28,255)); i=t%16
    for n,(a,p) in enumerate(pics):
        c=a.crop((i%4*C,i//4*C,i%4*C+C,i//4*C+C)); c.alpha_composite(p)
        for q,(u,v,z) in enumerate(SP):
            beat=(1.5+.37*q)/.15; ph=((t+beat*.31*q)%beat)/beat
            if ph<.34:
                k=max(0,1-abs(ph-.16)/.18); w=max(4,int(C*z*max(.2,k*1.1))); s2=st.resize((w,w),Image.LANCZOS); s2.putalpha(s2.getchannel('A').point(lambda v_:int(v_*k))); l=Image.new('RGBA',(C,C)); l.paste(s2,(int(C*u-w/2),int(C*v-w/2))); c.alpha_composite(l)
        sh.alpha_composite(c,(n*180+8,8))
    gif.append(sh.convert('RGB'))
gif[0].save('Bo-kim-cuong-dong.gif',save_all=True,append_images=gif[1:],duration=150,loop=0); gif[4].save('s14.png')
