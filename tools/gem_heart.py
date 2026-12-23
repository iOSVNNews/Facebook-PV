import cairocffi as c, math, colorsys, sys
OUT=sys.argv[1]; S=264
def heart(t):
    x=16*math.sin(t)**3; y=13*math.cos(t)-5*math.cos(2*t)-2*math.cos(3*t)-math.cos(4*t)
    return x/17.0,-y/17.0
# vertices spread evenly along the outline, the notch and the tip always among them
pts=[heart(2*math.pi*i/2000) for i in range(2000)]
L=[0]
for i in range(1,2001):
    a,b=pts[i-1],pts[i%2000]; L.append(L[-1]+math.hypot(a[0]-b[0],a[1]-b[1]))
half=L[1000]
def at(s):
    import bisect
    return pts[min(1999,bisect.bisect(L,s))%2000]
N=8
outer=[at(half*k/N) for k in range(N)]+[at(half+(L[-1]-half)*k/N) for k in range(N)]
M=len(outer); cx,cy=0,-.02
def ring(f,turn):
    r=[]
    for k in range(M):
        a=outer[k]; b=outer[(k+1)%M]
        p=((a[0]+b[0])/2,(a[1]+b[1])/2) if turn else a
        r.append((cx+(p[0]-cx)*f,cy+(p[1]-cy)*f))
    return r
mid=ring(.74,True); table=ring(.46,False)
STOPS=[(0,(1.0,.42,.62)),(.28,(.98,.24,.60)),(.52,(.62,.27,.93)),(.76,(.27,.42,1.0)),(1,(.30,.86,1.0))]
def tone(x,y):
    t=max(0,min(1,.5+.36*x+.46*y))
    for (a,ca),(b,cb) in zip(STOPS,STOPS[1:]):
        if t<=b:
            f=(t-a)/(b-a); return [ca[i]+(cb[i]-ca[i])*f for i in range(3)]
    return list(STOPS[-1][1])
def lit(rgb,l):
    return [v+(1-v)*l if l>0 else v*(1+l) for v in rgb]
sf=c.ImageSurface(c.FORMAT_ARGB32,S,S); g=c.Context(sf)
k=112; g.translate(S/2,S/2-3); g.scale(k,k); g.set_line_join(c.LINE_JOIN_ROUND)
def poly(ps):
    g.move_to(*ps[0]); [g.line_to(*p) for p in ps[1:]]; g.close_path()
# soft shadow under it
for i in range(10):
    g.save(); g.translate(0,.035); poly(outer); g.set_source_rgba(.10,.02,.25,.028); g.set_line_width(.02+.018*i); g.stroke(); g.restore()
def facet(ps,l):
    x=sum(p[0] for p in ps)/len(ps); y=sum(p[1] for p in ps)/len(ps)
    a=lit(tone(x,y),l); b=lit(tone(x+.12,y+.12),l-.16)
    xs=[p[0] for p in ps]; ys=[p[1] for p in ps]
    gr=c.LinearGradient(min(xs),min(ys),max(xs),max(ys)); gr.add_color_stop_rgb(0,*a); gr.add_color_stop_rgb(1,*[max(0,v) for v in b])
    poly(ps); g.set_source(gr); g.fill_preserve(); g.set_line_width(.012); g.stroke()
def light(ps,base,seed):
    x=sum(p[0] for p in ps)/len(ps)-cx; y=sum(p[1] for p in ps)/len(ps)-cy
    n=math.hypot(x,y) or 1
    d=(-x*.62-y*.78)/n
    return base+.07+.40*d+.18*math.sin(seed*2.4)
for i in range(M):
    j=(i+1)%M
    facet([outer[i],outer[j],mid[i]],light([outer[i],outer[j]],-.10,i))
    facet([outer[j],mid[i],mid[j]],light([outer[j]],.06,i+7))
for i in range(M):
    j=(i+1)%M
    facet([mid[i],table[i],table[j]],light([mid[i]],.10,i+3))
    facet([mid[i],mid[j],table[j]],light([table[j]],-.04,i+11))
poly(table)
gr=c.LinearGradient(-.4,-.45,.4,.45)
for t,col,l in ((0,(1,.72,.86),.45),(.45,(.93,.45,.86),.12),(1,(.42,.52,1),.05)): gr.add_color_stop_rgb(t,*lit(col,l))
g.set_source(gr); g.fill()
# a band of light across the table
g.save(); poly(table); g.clip(); g.move_to(-.5,-.02); g.line_to(-.18,-.6); g.line_to(.04,-.6); g.line_to(-.30,.12); g.close_path(); g.set_source_rgba(1,1,1,.34); g.fill()
g.move_to(-.16,.22); g.line_to(.26,-.6); g.line_to(.32,-.6); g.line_to(-.08,.28); g.close_path(); g.set_source_rgba(1,1,1,.22); g.fill(); g.restore()
# edges
g.set_source_rgba(1,1,1,.42); g.set_line_width(.011)
for i in range(M):
    j=(i+1)%M
    for a,b in ((outer[i],mid[i]),(outer[j],mid[i]),(mid[i],table[i]),(mid[i],table[j]),(table[i],table[j])): g.move_to(*a); g.line_to(*b)
g.stroke()
poly(outer); g.set_source_rgba(1,.90,1,.85); g.set_line_width(.026); g.stroke()
sf.write_to_png(OUT+'/face_gem_love_base@3x.png')
sp=c.ImageSurface(c.FORMAT_ARGB32,S,S); g=c.Context(sp)
def star(x,y,r):
    h=c.RadialGradient(x,y,0,x,y,r); h.add_color_stop_rgba(0,1,1,1,.55); h.add_color_stop_rgba(1,1,1,1,0); g.arc(x,y,r,0,7); g.set_source(h); g.fill()
    g.move_to(x,y-r)
    for i in range(4):
        a=-math.pi/2+i*math.pi/2; b=a+math.pi/4; e=a+math.pi/2
        g.curve_to(x+r*.12*math.cos(b),y+r*.12*math.sin(b),x+r*.12*math.cos(b),y+r*.12*math.sin(b),x+r*math.cos(e),y+r*math.sin(e))
    g.set_source_rgb(1,1,1); g.fill()
star(70,76,34); star(204,142,24); star(154,50,15)
sp.write_to_png(OUT+'/face_gem_love_part@3x.png')
