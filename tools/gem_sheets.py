from PIL import Image,ImageFilter,ImageDraw
import cairocffi as c, math, numpy as np
R='/home/claude/facebook-pv/resources/bundle/'
def frame(f,size,dy=0):
    i=Image.open(f).convert('RGBA'); i=i.crop(i.getbbox()); k=size/max(i.size); i=i.resize((round(i.width*k),round(i.height*k)),Image.LANCZOS)
    o=Image.new('RGBA',(264,264)); o.alpha_composite(i,((264-i.width)//2,(264-i.height)//2+dy)); return o
import subprocess,io,sys
def git(rev,f): return Image.open(io.BytesIO(subprocess.check_output(['git','-C','/home/claude/facebook-pv','show',f'{rev}:resources/bundle/{f}']))).convert('RGBA')
git('f37da9e','face_gem_love_base@3x.png').save(R+'face_gem1_love_base@3x.png',optimize=True)
git('76275c1','face_gem_love_base@3x.png').save(R+'face_gem6_love_base@3x.png',optimize=True)
flatpart=git('76275c1','face_gem_love_part@3x.png')
for k in range(1,5): frame(f'g{k}.png',238,4).save(R+f'face_gem{k+1}_love_base@3x.png',optimize=True)
def canvas():
    s=c.ImageSurface(c.FORMAT_ARGB32,264,264); return s,c.Context(s)
def pil(s):
    a=np.frombuffer(s.get_data(),np.uint8).reshape(264,264,4).astype(float); al=a[...,3:]/255; rgb=np.where(al>0,a[...,:3]/np.maximum(al,1e-6),0)[...,::-1]
    return Image.fromarray(np.dstack([np.clip(rgb,0,255),a[...,3]]).astype('uint8'),'RGBA')
def calm(tone):      # a softer middle, so that a face reads on the facets
    s,g=canvas(); h=c.RadialGradient(132,140,10,132,140,92); h.add_color_stop_rgba(0,*tone,.62); h.add_color_stop_rgba(.72,*tone,.50); h.add_color_stop_rgba(1,*tone,0); g.set_source(h); g.paint(); return pil(s)
DARK=(.23,.09,.04)
def eyes(kind):
    s,g=canvas(); g.set_line_cap(c.LINE_CAP_ROUND); g.set_line_join(c.LINE_JOIN_ROUND); g.set_line_width(9); g.set_source_rgb(*DARK)
    if kind=='care':
        for x in (94,170): g.new_sub_path(); g.arc(x,126,15,math.pi*1.08,math.pi*1.92)
        g.new_sub_path(); g.arc(132,134,14,.25,math.pi-.25); g.stroke()
    if kind=='haha':
        for a,b in ((82,1),(182,-1)): g.move_to(a,92); g.line_to(a+26*b,108); g.line_to(a,124)
        g.stroke()
    if kind=='wow':
        g.set_line_width(7)
        for x in (94,170): g.new_sub_path(); g.arc(x,82,15,math.pi*1.15,math.pi*1.85)
        g.stroke()
    if kind=='sad':
        g.set_line_width(8); g.move_to(76,94); g.line_to(104,78); g.move_to(188,94); g.line_to(160,78); g.stroke()
        for x in (96,168): ball(g,x,122,14,18)
        g.set_source_rgb(*DARK); g.set_line_width(8); g.new_sub_path(); g.arc(132,184,17,math.pi*1.12,math.pi*1.88); g.stroke()
    return pil(s)
def ball(g,x,y,w,h):
    g.save(); g.translate(x,y); g.scale(w,h); g.arc(0,0,1,0,7); g.restore(); g.set_source_rgb(*DARK); g.fill()
    g.set_source_rgb(1,1,1); g.arc(x-w*.28,y-h*.36,w*.36,0,7); g.fill(); g.arc(x+w*.34,y+h*.34,w*.17,0,7); g.fill()
B={'like':'h0','love':'h1','care':'h2','haha':'h2','wow':'h2','sad':'h2','angry':'h3'}; G=(1.0,.80,.24); O=(1.0,.36,.16)
for f,b in B.items():
    i=frame(b+'.png',240); 
    if f in('care','haha','wow','sad'): i.alpha_composite(calm(G))
    if f=='angry': i.alpha_composite(calm(O))
    e=eyes(f); glow=Image.new('RGBA',e.size,(255,244,200,0)); glow.putalpha(e.getchannel('A').filter(ImageFilter.GaussianBlur(3)).point(lambda v:int(v*.55)))
    i.alpha_composite(glow); i.alpha_composite(e)
    i.save(R+f'face_11_{f}_base@3x.png',optimize=True)
def old(f): return Image.open(R+f'face_1_{f}_part@3x.png').convert('RGBA')
for f in ('like','haha','wow','angry'): old(f).save(R+f'face_11_{f}_part@3x.png',optimize=True)
def small(name,size,x,y):
    i=Image.open(name).convert('RGBA'); i=i.crop(i.getbbox()); i=i.resize((round(size*i.width/max(i.size)),round(size*i.height/max(i.size))),Image.LANCZOS)
    o=Image.new('RGBA',(264,264)); sh=Image.new('RGBA',i.size,(60,0,30,255)); sh.putalpha(i.getchannel('A').point(lambda v:v//2)); t=Image.new('RGBA',(264,264)); t.alpha_composite(sh,(x-i.width//2,y-i.height//2+5)); o.alpha_composite(t.filter(ImageFilter.GaussianBlur(4))); o.alpha_composite(i,(x-i.width//2,y-i.height//2)); return o
small('g3.png',136,132,137).save(R+'face_11_love_part@3x.png',optimize=True)      # an ice stone on the ruby
small('g2.png',92,132,190).save(R+'face_11_care_part@3x.png',optimize=True)
# a tear cut like a stone
s,g=canvas(); X,Y=184,166
P=[(0,-34),(13,-10),(19,8),(13,24),(0,31),(-13,24),(-19,8),(-13,-10)]; Q=[(0,-12),(8,2),(9,12),(0,19),(-9,12),(-8,2)]
g.translate(X,Y); g.move_to(*P[0]); [g.line_to(*p) for p in P[1:]]; g.close_path(); g.set_source_rgb(.30,.66,1); g.fill()
cols=[(.80,.95,1),(.25,.60,1),(.12,.42,.95),(.18,.50,1),(.45,.80,1),(.62,.90,1),(.88,.98,1),(1,1,1)]
for i in range(8):
    a,b=P[i],P[(i+1)%8]; q=min(Q,key=lambda z:math.hypot(z[0]-(a[0]+b[0])/2,z[1]-(a[1]+b[1])/2)); g.move_to(*a); g.line_to(*b); g.line_to(*q); g.close_path(); g.set_source_rgb(*cols[i]); g.fill()
g.move_to(*Q[0]); [g.line_to(*q) for q in Q[1:]]; g.close_path(); g.set_source_rgb(.55,.85,1); g.fill()
pil(s).save(R+'face_11_sad_part@3x.png',optimize=True)
# one star, for the sparks the app sets twinkling
s,g=canvas(); g.translate(132,132); h=c.RadialGradient(0,0,0,0,0,70); h.add_color_stop_rgba(0,1,1,1,.85); h.add_color_stop_rgba(.35,1,1,1,.22); h.add_color_stop_rgba(1,1,1,1,0); g.arc(0,0,70,0,7); g.set_source(h); g.fill()
for r,w in ((128,.055),(62,.10)):
    g.save(); 
    if r==62: g.rotate(math.pi/4)
    g.move_to(0,-r)
    for i in range(4):
        b=-math.pi/4+i*math.pi/2; e=i*math.pi/2; q=r*w; g.curve_to(q*math.cos(b),q*math.sin(b),q*math.cos(b),q*math.sin(b),r*math.cos(e),r*math.sin(e))
    g.set_source_rgb(1,1,1); g.fill(); g.restore()
pil(s).resize((96,96),Image.LANCZOS).save(R+'face_spark@3x.png',optimize=True)
blank=Image.new('RGBA',(264,264)); 
for k in range(1,7): blank.save(R+f'face_gem{k}_love_part@3x.png',optimize=True)

C=176
def rows(kind,exposure):
    out=[]
    for i in range(16):
        subprocess.check_call([sys.executable,'-I','fin2.py',f'fr/{kind}_{i:02d}.raw','/tmp/gem/one.png','256','256',str(exposure)]); out.append(Image.open('/tmp/gem/one.png').convert('RGBA'))
    b=[f.getbbox() for f in out]; box=(min(x[0] for x in b),min(x[1] for x in b),max(x[2] for x in b),max(x[3] for x in b)); return out,box
def sheet(frames,box,size,dy,over,name):
    k=size/264*C/max(box[2]-box[0],box[3]-box[1]); S=Image.new('RGBA',(4*C,4*C)); w,h=round((box[2]-box[0])*k),round((box[3]-box[1])*k)
    for i,f in enumerate(frames):
        c=Image.new('RGBA',(C,C)); c.alpha_composite(f.crop(box).resize((w,h),Image.LANCZOS),((C-w)//2,(C-h)//2+round(dy*C/264)))
        if over: c.alpha_composite(over)
        S.alpha_composite(c,(i%4*C,i//4*C))
    S.save(R+f'turn_{name}.webp',quality=84,alpha_quality=92,method=6)
for n in range(1,6):
    f,b=rows(f's{n}',1.55 if n==1 else 1.35); sheet(f,b,240,4,None,f'gem{n}_love')
D={}
for f,bk in B.items():
    d='d'+bk[1]
    if d not in D: D[d]=rows(d,1.45)
    o=Image.new('RGBA',(264,264))
    if f in('care','haha','wow','sad'): o.alpha_composite(calm(G))
    if f=='angry': o.alpha_composite(calm(O))
    e=eyes(f); glow=Image.new('RGBA',e.size,(255,244,200,0)); glow.putalpha(e.getchannel('A').filter(ImageFilter.GaussianBlur(3)).point(lambda v:int(v*.55)))
    o.alpha_composite(glow); o.alpha_composite(e); sheet(*D[d],242,0,o.resize((C,C),Image.LANCZOS),'11_'+f)

F=['like','love','care','haha','wow','sad','angry']; st=Image.open(R+'face_spark@3x.png')
# a film of what the phone will show
films=[(f'turn_11_{f}.webp',f'face_11_{f}_part@3x.png') for f in F]+[(f'turn_gem{n}_love.webp',None) for n in range(1,6)]
pics=[(Image.open(R+a).convert('RGBA'),Image.open(R+b).convert('RGBA').resize((C,C),Image.LANCZOS) if b else None) for a,b in films]
gif=[]
SP=((.24,.24,.34),(.76,.36,.24),(.44,.70,.20),(.62,.14,.18))
for t in range(48):
    sh=Image.new('RGBA',(7*180+10,400),(24,24,28,255))
    for n,(a,p) in enumerate(pics):
        i=t%16; x,y=(n*180+8,8) if n<7 else ((n-7)*250+40,206); c=a.crop((i%4*C,i//4*C,i%4*C+C,i//4*C+C))
        if p: c.alpha_composite(p)
        for q,(u,v,z) in enumerate(SP):
            beat=(1.5+.37*q)/.15; ph=((t+beat*.31*q)%beat)/beat
            if ph<.34:
                k=1-abs(ph-.16)/.18; w=max(4,int(C*z*max(.2,k*1.1))); s2=st.resize((w,w),Image.LANCZOS); s2.putalpha(s2.getchannel('A').point(lambda v_:int(v_*max(0,k)))); 
                px,py=int(C*u-w/2),int(C*v-w/2); layer=Image.new('RGBA',(C,C)); layer.paste(s2,(px,py)); c.alpha_composite(layer)
        sh.alpha_composite(c,(x,y))
    gif.append(sh.convert('RGB'))
gif[0].save('/tmp/gem/Kim-cuong-dong.gif',save_all=True,append_images=gif[1:],duration=150//1,loop=0,optimize=True)
gif[3].save('/tmp/gem/dong1.png')
