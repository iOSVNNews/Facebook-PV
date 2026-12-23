import numpy as np, cv2, math
from PIL import Image, ImageDraw, ImageFilter
im=Image.open('/mnt/user-data/uploads/8ed5c2a6-image.png').convert('RGBA'); a=np.array(im); al=a[...,3].astype(float); al=np.clip((al-26)/(235-26),0,1)*255; a[...,3]=al.astype('uint8'); a[a[...,3]==0]=0
a[352:362][...,3][:, 1100:1330]=a[352:362][...,3][:, 1100:1330]
F=['like','love','haha','wow','sad','angry']; X={12:[(0,356),(358,712),(712,1086),(1086,1454),(1456,1808),(1808,2172)],13:[(0,356),(357,700),(700,1062),(1050,1450),(1449,1814),(1815,2172)]}; Y={12:(0,354),13:(356,724)}
n,L,st,_=cv2.connectedComponentsWithStats((a[...,3]>20).astype('uint8'),connectivity=8)
def cell(s,f):
    x0,x1=X[s][F.index(f)]; y0,y1=Y[s]; o=np.zeros_like(a); lab=L[y0:y1,x0:x1]; keep=np.zeros(lab.shape,bool)
    for i in np.unique(lab):
        if i and st[i][4]>40:
            cx=st[i][0]+st[i][2]/2
            if x0<=cx<x1 or st[i][2]>500: keep|=lab==i
    keep=cv2.dilate(keep.astype('uint8'),np.ones((5,5)))>0; o=a[y0:y1,x0:x1].copy(); o[~keep]=0; return Image.fromarray(o)
def fit(i,S=264,room=260):
    b=i.getchannel('A').point(lambda v:255 if v>30 else 0).getbbox(); i=i.crop(b); k=room/max(i.size); pre=np.array(i).astype('float32'); pre[...,:3]*=pre[...,3:]/255; w,h=round(i.width*k),round(i.height*k); r=cv2.resize(pre,(w,h),interpolation=cv2.INTER_AREA if k<1 else cv2.INTER_CUBIC).clip(0,255); m=np.maximum(r[...,3:],1e-3)/255; r[...,:3]=np.clip(r[...,:3]/m,0,255); i=Image.fromarray(r.clip(0,255).astype('uint8')); o=Image.new('RGBA',(S,S)); o.paste(i,((S-w)//2,(S-h)//2)); return o
def heart(d,x,y,s,rot,col,edge):
    p=[]
    for t in np.linspace(0,2*math.pi,90): u=16*math.sin(t)**3/17; v=-(13*math.cos(t)-5*math.cos(2*t)-2*math.cos(3*t)-math.cos(4*t))/17; p.append((x+s*(u*math.cos(rot)-v*math.sin(rot)),y+s*(u*math.sin(rot)+v*math.cos(rot))))
    d.polygon(p,fill=col); d.line(p+p[:2],fill=edge,width=max(2,int(s*.12)),joint='curve')
def care(s):
    i=cell(s,'haha'); v=np.array(i).astype('float32'); x0=X[s][2][0]; y0=Y[s][0]
    ox,oy=(820-x0,122-y0) if s==12 else (814-x0,460-y0); w,h=(186,158) if s==12 else (196,164)
    box=v[oy:oy+h,ox:ox+w]; r,g,b=box[...,0],box[...,1],box[...,2]
    good=(r>225)&(g>135)&(b<95)&(r-g>20)&(g-b>75)&(r-g<105); good=cv2.erode(good.astype('uint8'),np.ones((7,7)))>0
    # the mouth: what is dark or pink, and joined to its middle
    bad=((r<215)|(b>70))&~((g>r)&(g>70)); q=cv2.morphologyEx(bad.astype('uint8'),cv2.MORPH_CLOSE,np.ones((5,5))); nn,ll,ss,_=cv2.connectedComponentsWithStats(q); mid=ll[int(h*.52),int(w*.42)]
    if not mid: mid=1+np.argmax(ss[1:,4])
    P_=[(830,166),(966,131),(985,138),(985,182),(960,196),(930,258),(918,266),(893,268),(858,252),(833,216)] if s==12 else [(826,524),(870,509),(973,469),(992,476),(997,522),(987,570),(950,608),(905,618),(858,602),(830,562)]
    m_=np.zeros((h,w),'uint8'); cv2.fillPoly(m_,[np.array([(x-x0-ox,y-y0-oy) for x,y in P_],'int32')],1); mouth=m_>0; good&=~(cv2.dilate(m_,np.ones((7,7)))>0)
    f=box[...,:3].copy(); f[~good]=f[good].mean(0)
    for k in(31,15,7,3):
        for _ in range(140): bl=cv2.blur(f,(k,k)); f[~good]=bl[~good]
    soft=cv2.GaussianBlur(mouth.astype('float32'),(0,0),1.2)[...,None]; box[...,:3]=box[...,:3]*(1-soft)+f*soft; v[oy:oy+h,ox:ox+w]=box
    o=Image.fromarray(v.clip(0,255).astype('uint8')); K=4; big=Image.new('RGBA',(o.width*K,o.height*K)); d=ImageDraw.Draw(big)
    cx,cy=((893-x0,190-y0) if s==12 else (908-x0,535-y0)); rx,ry,rot=(34,24,-.18) if s==12 else (40,28,-.17); pts=[(K*(cx+rx*math.cos(t)*math.cos(rot)-ry*math.sin(t)*math.sin(rot)),K*(cy+rx*math.cos(t)*math.sin(rot)+ry*math.sin(t)*math.cos(rot))) for t in np.linspace(.08*math.pi,.92*math.pi,50)]
    d.line(pts,fill=(74,32,10,255),width=10*K,joint='curve'); [d.ellipse((p[0]-5*K,p[1]-5*K,p[0]+5*K,p[1]+5*K),fill=(74,32,10,255)) for p in(pts[0],pts[-1])]
    if s==12:
        dd=np.array(o); lab=L[Y[s][0]:Y[s][1],X[s][2][0]:X[s][2][1]]; ray=np.isin(lab,[k for k in range(1,n) if 1000<st[k][0]<1090 and st[k][1]<130 and 400<st[k][4]<2000]); dd[cv2.dilate(ray.astype('uint8'),np.ones((7,7)))>0]=0; o=Image.fromarray(dd); hs=((1036,60,24,.25),(1062,112,15,-.2))
    else: hs=((1030,398,24,.25),(1046,448,14,-.2))
    for x,y,z,t in hs: heart(d,K*(x-x0),K*(y-y0),K*z,t,(255,62,98,255),(196,16,52,255)); d.ellipse([K*(x-x0-z*.55),K*(y-y0-z*.62),K*(x-x0-z*.12),K*(y-y0-z*.32)],fill=(255,205,215,235))
    o.alpha_composite(big.resize(o.size,Image.LANCZOS)); return o
if __name__=='__main__':
    import sys
    O=['like','love','care','haha','wow','sad','angry']; sh=Image.new('RGB',(7*200,2*210+60),(48,50,58))
    for r,s in enumerate((12,13)):
        for j,f in enumerate(O):
            i=fit(care(s) if f=='care' else cell(s,f)); t=i.resize((190,190),Image.LANCZOS); sh.paste(t,(j*200+5,r*210+5),t); t=i.resize((44,44),Image.LANCZOS); sh.paste(t,(30+r*700+j*50,428),t)
            if len(sys.argv)>1: i.save(f'{sys.argv[1]}/face_{s}_{f}_base@3x.png')
    sh.save('/tmp/fest.png')
