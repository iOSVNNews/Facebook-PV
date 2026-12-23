import cv2,numpy as np
Z=8
def M(): return np.zeros((264*Z,264*Z),np.uint8)
def P(p): return tuple(int(round(v*Z)) for v in p)
def line(m,pts,w): 
    for a,b in zip(pts,pts[1:]): cv2.line(m,P(a),P(b),255,int(w*Z),cv2.LINE_AA)
def arc(m,x,y,rx,ry,a0,a1,w): line(m,[(x+rx*np.cos(t),y+ry*np.sin(t)) for t in np.linspace(np.radians(a0),np.radians(a1),24)],w)
def oval(m,x,y,w,h): cv2.ellipse(m,P((x,y)),(int(w*Z),int(h*Z)),0,0,360,255,-1,cv2.LINE_AA)
def poly(m,pts): cv2.fillPoly(m,[np.array([P(p) for p in pts],np.int32)],255,cv2.LINE_AA)
def save(m,n): cv2.imwrite(f'mk_{n}.png',cv2.resize(m,(264,264),interpolation=cv2.INTER_AREA))
m=M(); cv2.circle(m,P((132,132)),int(119*Z),255,-1); save(m,'disc')
m=M(); arc(m,90,122,21,21,198,342,14); arc(m,174,122,21,21,198,342,14); arc(m,132,134,17,13,20,160,11); save(m,'care_d')
m=M(); line(m,[(66,84),(103,106),(66,128)],15); line(m,[(198,84),(161,106),(198,128)],15); save(m,'haha_d')
t=np.linspace(0,1,30); low=[(132+58*np.cos(a),146+58*np.sin(a)*1.02) for a in np.linspace(0,np.pi,40)]
m=M(); poly(m,low); save(m,'haha_r')
m=M(); poly(m,[(80,146),(184,146),(180,165),(84,165)]); save(m,'haha_w')
m=M(); arc(m,90,82,20,18,205,335,11); arc(m,174,82,20,18,205,335,11); save(m,'wow_d')
m=M(); oval(m,90,120,19,25); oval(m,174,120,19,25); save(m,'wow_e')
m=M(); oval(m,132,190,20,28); save(m,'wow_r')
m=M(); line(m,[(62,92),(104,72)],13); line(m,[(202,92),(160,72)],13); oval(m,92,124,18,23); oval(m,172,124,18,23); arc(m,132,206,25,21,200,340,13); save(m,'sad_d')
m=M(); T=[(200+0,122)]+[(200+20*np.cos(a),166+20*np.sin(a)) for a in np.linspace(-.45,np.pi+.45,24)]; poly(m,T); save(m,'sad_b')
m=M(); line(m,[(56,82),(112,112)],18); line(m,[(208,82),(152,112)],18); oval(m,92,140,17,20); oval(m,172,140,17,20); arc(m,132,212,28,24,205,335,14); save(m,'angry_d')
