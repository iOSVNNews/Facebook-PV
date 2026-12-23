import sys; sys.path.insert(0,'/tmp/gem')
from faces import small,fit
from PIL import Image,ImageFilter,ImageChops
import io,subprocess
K=lambda n: Image.open(f'/tmp/gem/k_{n}.png').convert('RGBA')
# body, what is set into it and turns with it, what the app moves by itself
LAY={'like':(['like_h','like_c'],[]),'care':(['disc','care_d'],['HEART','care_h']),'haha':(['disc','haha_d'],['haha_r','haha_w']),'wow':(['disc','wow_d'],['wow_e','wow_r']),'sad':(['disc','sad_d'],['sad_b']),'angry':(['angry_h','angry_disc'],['angry_d','angry_w'])}
def seat(o,l,plain=False):
    if not plain:
        a=l.getchannel('A'); r=ImageChops.multiply(a.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(.8)),o.getchannel('A')); s=a.filter(ImageFilter.GaussianBlur(5))
        d=Image.new('RGBA',o.size,(70,15,0,0)); d.putalpha(s.point(lambda v:int(v*.65))); t=Image.new('RGBA',o.size); t.paste(d,(0,5),d); o.alpha_composite(t)
        e=Image.new('RGBA',o.size,(255,246,205,0)); e.putalpha(r.point(lambda v:int(v*.5))); o.alpha_composite(e)
    o.alpha_composite(l)
def heart():
    i=Image.open('/tmp/gem/g2.png').convert('RGBA'); i=i.crop(i.getbbox()); i=i.resize((128,round(128*i.height/i.width)),Image.LANCZOS); o=Image.new('RGBA',(264,264)); o.alpha_composite(i,(132-64,190-i.height//2)); return o
def stack(names,get,o=None):
    for n,x in enumerate(names):
        o=o or Image.new('RGBA',(264,264)); seat(o,heart() if x=='HEART' else get(x),plain=x in('disc','angry_disc','angry_h','like_h','like_c'))
    return o or Image.new('RGBA',(264,264))
def love(): return Image.open('/tmp/v45/Payload/Facebook.app/FacebookPV.bundle/face_gem1_love_base@3x.png').convert('RGBA')
F=['like','love','care','haha','wow','sad','angry']
def still(f): return love() if f=='love' else stack(LAY[f][0],K)
def moving(f): return Image.new('RGBA',(264,264)) if f=='love' else stack(LAY[f][1],K)
