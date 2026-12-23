exec(open('masks.py').read())
from PIL import Image
def mir(p): return [(264-x,y) for x,y in p]
m=M(); L=[(44,86),(124,90),(121,114),(104,136),(76,138),(54,122)]; poly(m,L); poly(m,mir(L)); line(m,[(118,96),(146,96)],12); line(m,[(48,92),(33,87)],10); line(m,[(216,92),(231,87)],10); save(m,'haha_d')
low=[(132+54*np.cos(a),158+46*np.sin(a)) for a in np.linspace(0,np.pi,40)]
m=M(); poly(m,low); save(m,'haha_r')
m=M(); poly(m,[(83,158),(181,158),(176,177),(88,177)]); save(m,'haha_w')
m=M(); arc(m,86,108,24,24,198,342,15); arc(m,178,108,24,24,198,342,15); save(m,'care_d')
m=M(); 
for s in (-1,1): cv2.ellipse(m,P((132+s*58,196)),(int(24*Z),int(19*Z)),-s*28,0,360,255,-1,cv2.LINE_AA)
save(m,'care_h')
m=M(); line(m,[(60,92),(104,72)],14); line(m,[(204,92),(160,72)],14); oval(m,92,126,19,24); oval(m,172,126,19,24); arc(m,132,212,26,22,200,340,14); save(m,'sad_d')
T=lambda cx,cy,k:[(cx,cy-46*k)]+[(cx+21*k*np.cos(a),cy+21*k*np.sin(a)) for a in np.linspace(-.45,np.pi+.45,24)]
m=M(); poly(m,T(202,172,1.05)); poly(m,T(68,182,.72)); save(m,'sad_b')
m=M(); cv2.circle(m,P((132,148)),int(106*Z),255,-1); save(m,'angry_disc')
H=[(58,92),(44,62),(38,34),(46,8),(62,30),(82,46),(106,54)]
m=M(); poly(m,H); poly(m,mir(H)); save(m,'angry_h')
m=M(); line(m,[(64,104),(114,132)],19); line(m,[(200,104),(150,132)],19); oval(m,94,156,17,18); oval(m,170,156,17,18); save(m,'angry_d')
low=[(92,214),(104,196),(132,190),(160,196),(172,214)]
m=M(); poly(m,[(90,220),(100,198),(132,190),(164,198),(174,220),(132,212)]); save(m,'angry_w')
# the thumb: hand and cuff apart
a=np.array(Image.open('/home/claude/facebook-pv/resources/bundle/face_1_like_part@3x.png').convert('RGBA'))[...,3]; b=(a>150).astype(np.uint8); n,lab,st,_=cv2.connectedComponentsWithStats(b)
print(n,st[1:,:5].tolist())
np.save('lab.npy',lab)
for i,nm in ((1,'like_h'),(2,'like_c')):
    q=(lab==i).astype(np.uint8)*255; k=234/146; A=np.float32([[k,0,132-k*134.5+(8 if i==2 else -3)],[0,k,132-k*132]]); save2=cv2.warpAffine(q,A,(264,264),flags=cv2.INTER_CUBIC); cv2.imwrite(f'mk_{nm}.png',cv2.GaussianBlur(save2,(0,0),1.2))
