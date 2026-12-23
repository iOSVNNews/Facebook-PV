# gemify.py mask.png seed step cap slope : the white of a 264 mask becomes cut stones, in place
import numpy as np, sys, cv2
from scipy.spatial import Delaunay
f,seed,step,cap,slope=sys.argv[1],int(sys.argv[2]),*map(float,sys.argv[3:6]); Z=4
a=cv2.resize(cv2.imread(f,0),None,fx=Z,fy=Z,interpolation=cv2.INTER_CUBIC); m0=(a>127).astype('uint8'); k=2*1.16/(264*Z); tr=[]
girdle=min(.03,cap*.3)
for c in cv2.findContours(m0,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_NONE)[0]:
    if cv2.contourArea(c)<60: continue
    poly=cv2.approxPolyDP(c.astype(np.float32),max(1.6,min(8,step/k*.16)),True)[:,0,:]; pts=[]
    for i in range(len(poly)):
        p,q=poly[i],poly[(i+1)%len(poly)]; n=max(1,int(round(np.hypot(*(q-p))*k/step))); pts+=[p+(q-p)*j/n for j in range(n)]
    pts=np.array(pts); mm=np.zeros_like(m0); cv2.fillPoly(mm,[pts.round().astype(np.int32)],1); D=cv2.distanceTransform(mm,cv2.DIST_L2,5); H,Wd=mm.shape
    def inside(p): x,y=int(round(p[0])),int(round(p[1])); return 0<=y<H and 0<=x<Wd and mm[y,x]>0
    x0,y0=pts.min(0); x1,y1=pts.max(0)
    def surface(sd,st,cp,sl,sign):
        rng=np.random.default_rng(sd); g=st/k; W=[]
        for r,y in enumerate(np.arange(y0,y1,g*.87)):
            for x in np.arange(x0+(r%2)*g/2,x1,g):
                p=np.array([x,y])+rng.uniform(-.17,.17,2)*g
                if inside(p) and D[int(p[1]),int(p[0])]*k>st*.33: W.append(p)
        if not W:
            y,x=np.unravel_index(D.argmax(),D.shape); W=[np.array([x,y],float)]
        P=np.vstack([pts,np.array(W)]); h=np.concatenate([np.zeros(len(pts)),[min(cp,sl*D[int(p[1]),int(p[0])]*k) for p in W]])
        for t in Delaunay(P).simplices:
            if not inside(P[t].mean(0)): continue
            X=[np.array([(P[i][0]-132*Z)*k,-(P[i][1]-132*Z)*k,sign*(girdle+h[i])]) for i in t]; n=np.cross(X[1]-X[0],X[2]-X[0])
            if np.linalg.norm(n)<1e-9: continue
            tr.append(X if n[2]*sign>0 else [X[0],X[2],X[1]])
    surface(seed,step,cap,slope,1); surface(seed+5,step*1.12,cap*1.15,slope*1.35,-1)
    u=np.array([0,0,girdle])
    for i in range(len(pts)):
        p,q=pts[i],pts[(i+1)%len(pts)]; A,B=[np.array([(z[0]-132*Z)*k,-(z[1]-132*Z)*k,0]) for z in (p,q)]; o=np.array([B[1]-A[1],-(B[0]-A[0]),0]); mid=(p+q)/2+np.array([o[0],-o[1]])*4/(np.linalg.norm(o)+1e-9)
        if inside(mid): o=-o
        for X in ([A+u,B+u,A-u],[B+u,B-u,A-u]):
            n=np.cross(X[1]-X[0],X[2]-X[0]); tr.append(X if n@o>0 else [X[0],X[2],X[1]])
print(len(tr),file=sys.stderr)
for X in tr: print(*['%.5f'%v for p in X for v in p])
