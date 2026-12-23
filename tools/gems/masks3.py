exec(open('masks.py').read())
def mir(p): return [(264-x,y) for x,y in p]
m=M(); L=[(68,95),(100,110),(68,125)]; line(m,L,13); line(m,mir(L),13); save(m,'haha_e')
