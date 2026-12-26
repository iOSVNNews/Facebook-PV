# Peach (1 to 5) and apricot (6 to 8) petals for the Tết look: petal_1..8@3x.png. draw_petals.py <folder>
import cairocffi as C, math, sys, os
from PIL import Image, ImageFilter
import numpy as np
S=512; P=math.pi
def col(h,a=1): return tuple(int(h[i:i+2],16)/255 for i in(0,2,4))+(a,)
def new(): s=C.ImageSurface(C.FORMAT_ARGB32,S,S); return s,C.Context(s)
def img(s): s.flush(); a=np.frombuffer(bytes(s.get_data()),np.uint8).reshape(S,S,4).astype('f4').copy(); m=np.maximum(a[...,3:],1)/255; a[...,:3]=np.clip(a[...,:3]/m,0,255); return Image.fromarray(a[...,[2,1,0,3]].astype('uint8'))
def petal(c,w,h,notch,lean=0):                   # stands on its foot at 0,0 and grows upwards
    c.new_path(); c.move_to(0,0); c.curve_to(-w*.55+lean,-h*.12,-w*1.02+lean,-h*.55,-w*.62+lean,-h*.90); c.curve_to(-w*.42+lean,-h*1.05,-w*.14+lean,-h*1.03,lean,-h*(1-notch))
    c.curve_to(w*.14+lean,-h*1.03,w*.42+lean,-h*1.05,w*.62+lean,-h*.90); c.curve_to(w*1.02+lean,-h*.55,w*.55+lean,-h*.12,0,0); c.close_path()
def body(c,w,h,notch,lean=0,deep='E23A78',mid='FF86B0',pale='FFE3EC',veins=5,rim='FFC4D8',line='E8558E',shade='D83A7A',edge='E0608F'):
    g=C.RadialGradient(0,-h*.02,h*.02,lean*.6,-h*.30,h*.92); [g.add_color_stop_rgba(o,*col(x)) for o,x in((0,deep),(.34,mid),(.78,pale),(1,rim))]
    petal(c,w,h,notch,lean); c.set_source(g); c.fill_preserve(); c.save(); c.clip(); c.set_line_cap(C.LINE_CAP_ROUND)
    for i in range(-(veins//2),veins//2+1): c.set_source_rgba(*col(line,.30)); c.set_line_width(h*.012); c.move_to(0,-h*.05); c.curve_to(i*w*.10,-h*.3,i*w*.24+lean*.5,-h*.55,i*w*.25+lean,-h*(.86-.03*abs(i))); c.stroke()
    g=C.LinearGradient(-w,-h,w*.6,0); g.add_color_stop_rgba(0,1,1,1,.60); g.add_color_stop_rgba(.45,1,1,1,0); c.set_source(g); c.paint(); g=C.LinearGradient(w,-h*.5,-w*.2,-h*.4); g.add_color_stop_rgba(0,*col(shade,.34)); g.add_color_stop_rgba(.6,*col(shade,0)); c.set_source(g); c.paint(); c.restore()
    petal(c,w,h,notch,lean); c.set_source_rgba(*col(edge,.45)); c.set_line_width(h*.012); c.stroke()
def one(): s,c=new(); c.translate(256,470); body(c,190,420,.07); return img(s)
def two(): s,c=new(); c.translate(200,460); c.rotate(.12); body(c,150,410,.10,70,'D92F70','FF78A8','FFD6E4'); return img(s)
def curled():                                    # seen from the side: its back, and the rim turned over
    s,c=new(); c.translate(256,470); body(c,120,410,.04,-40,'C92866','F56A9C','FFC2D6',3)
    c.new_path(); c.move_to(-4,-8); c.curve_to(96,-90,132,-290,16,-396); c.curve_to(40,-280,26,-130,-4,-8); g=C.LinearGradient(-20,0,140,0); g.add_color_stop_rgba(0,*col('FF9DBF')); g.add_color_stop_rgba(1,*col('FFF0F5')); c.set_source(g); c.fill(); return img(s)
def small(): s,c=new(); c.translate(256,430); body(c,170,330,.05,0,'EE5A8E','FFA6C4','FFF1F6',3); return img(s)
GOLD=dict(rim='FFD84A',line='F0A000',shade='F09A00',edge='E89A00')
def mai(): s,c=new(); c.translate(256,452); body(c,212,385,.015,0,'F29A00','FFC61E','FFF29A',5,**GOLD); return img(s)
def mai2(): s,c=new(); c.translate(220,450); c.rotate(.1); body(c,160,385,.03,46,'EE9000','FFBE14','FFEE8A',3,**GOLD); return img(s)
def blossom(gold=False):
    s,c=new(); c.translate(256,262)
    for i in range(5): c.save(); c.rotate(i*2*P/5); c.translate(0,-8); body(c,132,220,.015,0,'F09400','FFC41C','FFF090',3,**GOLD) if gold else body(c,118,222,.07,0,'D8306E','FF7FAC','FFDDE8',3); c.restore()
    g=C.RadialGradient(0,0,2,0,0,62); g.add_color_stop_rgba(0,*col('C85A00' if gold else 'B81850',.95)); g.add_color_stop_rgba(1,*col('C85A00' if gold else 'B81850',0)); c.set_source(g); c.arc(0,0,62,0,2*P); c.fill()
    for i in range(15): a=i*2*P/15+.1; r=62+22*(i%3); x,y=r*math.cos(a),r*math.sin(a); c.set_source_rgba(*col('FFF0B0' if gold else 'FFE3EA')); c.set_line_width(5); c.move_to(0,0); c.line_to(x,y); c.stroke(); c.set_source_rgba(*col('D9541E' if gold else 'FFC83A')); c.arc(x,y,10,0,2*P); c.fill()
    c.set_source_rgba(*col('FFE27A')); c.arc(0,0,15,0,2*P); c.fill(); return img(s)
def draw():
    return [f() for f in (one,two,curled,small,blossom,mai,mai2,lambda:blossom(True))]
if __name__=='__main__':
    for i,o in enumerate(draw(),1): o.resize((90,90),Image.LANCZOS).save(os.path.join(sys.argv[1],f'petal_{i}@3x.png'),optimize=False)
