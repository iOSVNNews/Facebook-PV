import numpy as np,sys
from PIL import Image,ImageFilter
S=int(sys.argv[3]); O=int(sys.argv[4]); a=np.fromfile(sys.argv[1],dtype=np.float32).reshape(S,S,4); rgb,al=np.maximum(a[...,:3],0).copy(),a[...,3]
m=al>0; rgb[m]/=al[m][:,None]
out=1-np.exp(-float(sys.argv[5])*rgb); out=np.clip(out,0,1)**.80
g=out.mean(-1,keepdims=True); out=np.clip(g+(out-g)*1.30,0,1); out=np.clip(.5+(out-.5)*1.10+.03,0,1); out=np.where(m[...,None],out,.6)
hot=np.clip(out.min(-1,keepdims=True)-.62,0,1)*al[...,None]
b=np.asarray(Image.fromarray((np.clip(np.repeat(hot,3,-1)*2.6,0,1)*255).astype('uint8')).filter(ImageFilter.GaussianBlur(S/70)))/255.
out=np.clip(out+b*.5,0,1)
im=Image.fromarray((np.dstack([out,al])*255+.5).astype('uint8'),'RGBA').resize((O,O),Image.LANCZOS); im.save(sys.argv[2])
