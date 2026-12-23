from PIL import Image,ImageFilter
import cairocffi as c, math, numpy as np
def canvas(S=264): s=c.ImageSurface(c.FORMAT_ARGB32,S,S); return s,c.Context(s)
def pil(s):
    S=s.get_width(); a=np.frombuffer(s.get_data(),np.uint8).reshape(S,S,4).astype(float); al=a[...,3:]/255; rgb=np.where(al>0,a[...,:3]/np.maximum(al,1e-6),0)[...,::-1]
    return Image.fromarray(np.dstack([np.clip(rgb,0,255),a[...,3]]).astype('uint8'),'RGBA')
def grad(x0,y0,x1,y1,*st):
    g=c.LinearGradient(x0,y0,x1,y1); [g.add_color_stop_rgba(*q) for q in st]; return g
def table(kind):                              # the clear face of the stone, lit from above
    s,g=canvas(); R=84; 
    top,mid,low={'gold':((1,.93,.42),(1,.76,.12),(.98,.52,.04)),'red':((1,.55,.36),(1,.24,.16),(.80,.05,.12))}[kind]
    n=16
    def ring(r):
        for i in range(n):
            a=(i+.5)*2*math.pi/n; g.line_to(132+r*math.cos(a),132+r*math.sin(a))
        g.close_path()
    ring(R); g.set_source(grad(100,50,150,216,(0,*top,.97),(.5,*mid,.95),(1,*low,.93))); g.fill()
    # light coming back out of the depth, and the lamp on the surface
    h=c.RadialGradient(132,188,4,132,176,70); h.add_color_stop_rgba(0,1,.96,.62,.62 if kind=='gold' else .30); h.add_color_stop_rgba(1,1,.9,.4,0); ring(R); g.set_source(h); g.fill()
    g.save(); ring(R); g.clip(); g.translate(108,74); g.rotate(-.42); g.scale(1,.42); g.arc(0,0,46,0,7); g.restore(); g.set_source(grad(100,46,120,104,(0,1,1,1,.75),(1,1,1,1,.05))); g.fill()
    ring(R); g.set_source(grad(60,40,200,226,(0,1,1,1,.95),(.5,1,1,.8,.35),(1,1,1,1,.7))); g.set_line_width(2.6); g.stroke()
    return pil(s)
INK=(.20,.07,.05)
def eye(g,x,y,w,h,look=0):
    g.save(); g.translate(x,y); g.scale(w,h); g.arc(0,0,1,0,7); g.restore(); g.set_source(grad(x,y-h,x,y+h,(0,.12,.04,.06,1),(1,.42,.16,.08,1))); g.fill()
    g.set_source_rgb(1,1,1); g.arc(x-w*.30,y-h*.38,w*.40,0,7); g.fill(); g.arc(x+w*.36,y+h*.36,w*.20,0,7); g.fill()
def line(g,w): g.set_line_width(w); g.set_line_cap(c.LINE_CAP_ROUND); g.set_line_join(c.LINE_JOIN_ROUND); g.set_source_rgb(*INK)
def cheeks(g,y=150):
    for x in (76,188):
        h=c.RadialGradient(x,y,0,x,y,17); h.add_color_stop_rgba(0,1,.22,.32,.60); h.add_color_stop_rgba(1,1,.3,.3,0); g.arc(x,y,17,0,7); g.set_source(h); g.fill()
def base(f):
    s,g=canvas(); line(g,9.5)
    if f=='care':
        cheeks(g,142)
        for x in (97,167): g.new_sub_path(); g.arc(x,124,16,math.pi*1.08,math.pi*1.92)
        line(g,9.5); g.new_sub_path(); g.arc(132,131,13,.3,math.pi-.3); g.stroke()
    if f=='haha':
        cheeks(g,146); line(g,10)
        for a,b in ((82,1),(182,-1)): g.move_to(a,92); g.line_to(a+27*b,109); g.line_to(a,126)
        g.stroke()
    if f=='wow':
        cheeks(g,152); line(g,7.5)
        for x in (98,166): g.new_sub_path(); g.arc(x,86,15,math.pi*1.15,math.pi*1.85)
        g.stroke()
    if f=='sad':
        line(g,8.5); g.move_to(76,98); g.line_to(106,82); g.move_to(188,98); g.line_to(158,82); g.stroke()
        for x in (98,166): eye(g,x,124,14.5,18.5)
        line(g,9); g.new_sub_path(); g.arc(132,184,17,math.pi*1.12,math.pi*1.88); g.stroke()
    return pil(s)
def part(f):
    s,g=canvas()
    if f=='haha':
        g.move_to(84,140); g.curve_to(110,146,154,146,180,140); g.curve_to(184,176,160,204,132,204); g.curve_to(104,204,80,176,84,140); g.close_path(); p=g.copy_path(); g.set_source(grad(0,140,0,204,(0,.36,.02,.10,1),(1,.62,.05,.16,1))); g.fill()
        g.append_path(p); g.save(); g.clip(); g.arc(132,206,30,0,7); g.set_source(grad(0,176,0,206,(0,1,.50,.56,1),(1,1,.28,.42,1))); g.fill(); g.rectangle(70,134,124,21); g.set_source_rgb(1,1,1); g.fill(); g.restore()
    if f=='wow':
        for x in (98,166): eye(g,x,120,16,21)
        g.save(); g.translate(132,177); g.scale(15,21); g.arc(0,0,1,0,7); g.restore(); g.set_source(grad(0,156,0,198,(0,.36,.02,.10,1),(1,.80,.12,.24,1))); g.fill()
    if f=='angry':
        for x in (100,164): eye(g,x,132,15,17)
        g.set_line_width(12); g.set_line_cap(c.LINE_CAP_ROUND); g.set_source_rgb(.26,.02,.05); g.move_to(74,98); g.line_to(114,116); g.move_to(190,98); g.line_to(150,116); g.stroke()
        g.set_line_width(9.5); g.new_sub_path(); g.arc(132,190,18,math.pi*1.12,math.pi*1.88); g.stroke()
    return pil(s)
def small(name,size,x,y):
    i=Image.open(name).convert('RGBA'); i=i.crop(i.getbbox()); i=i.resize((round(size*i.width/max(i.size)),round(size*i.height/max(i.size))),Image.LANCZOS)
    t=Image.new('RGBA',(264,264)); sh=Image.new('RGBA',i.size,(90,20,0,255)); sh.putalpha(i.getchannel('A').point(lambda v:v//2)); t.alpha_composite(sh,(x-i.width//2,y-i.height//2+5)); o=t.filter(ImageFilter.GaussianBlur(4)); o.alpha_composite(i,(x-i.width//2,y-i.height//2)); return o
def fit(im,size,box=None,C=264,dy=0):
    box=box or im.getbbox(); k=size*C/264/max(box[2]-box[0],box[3]-box[1]); i=im.crop(box).resize((round((box[2]-box[0])*k),round((box[3]-box[1])*k)),Image.LANCZOS)
    o=Image.new('RGBA',(C,C)); o.alpha_composite(i,((C-i.width)//2,(C-i.height)//2+dy)); return o
def over(f):
    o=table('red' if f=='angry' else 'gold'); b=base(f); o.alpha_composite(b); return o
GOLD=('care','haha','wow','sad')
R='/home/claude/facebook-pv/resources/bundle/'
def parts(f):
    if f=='care': return small('/tmp/gem/g2.png',96,132,190)
    if f=='sad': return Image.open(R+'face_11_sad_part@3x.png').convert('RGBA')
    return part(f)
