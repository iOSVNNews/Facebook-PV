// A heart cut like a stone, lit by coloured lamps, traced with refraction and inner reflection.
#define BN 3
#ifndef IO
#define IO 1.7
#endif
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
typedef struct{double x,y,z;} V; static int W;
static V v(double x,double y,double z){V r={x,y,z};return r;}
static V add(V a,V b){return v(a.x+b.x,a.y+b.y,a.z+b.z);} static V sub(V a,V b){return v(a.x-b.x,a.y-b.y,a.z-b.z);}
static V mul(V a,double k){return v(a.x*k,a.y*k,a.z*k);} static double dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
static V cross(V a,V b){return v(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x);} static V unit(V a){return mul(a,1/sqrt(dot(a,a)));}
typedef struct{V a,b,c,n;} T; static T t[4000]; static int nt;
static void tri(V a,V b,V c,V in){V n=unit(cross(sub(b,a),sub(c,a)));if(dot(n,sub(a,in))<0){V s=b;b=c;c=s;n=mul(n,-1);}t[nt++]=(T){a,b,c,n};}
static int hit(V o,V d,double *best,int skip){int at=-1;*best=1e9;for(int i=0;i<nt;i++){if(i==skip)continue;
 V e=sub(t[i].b,t[i].a),f=sub(t[i].c,t[i].a),p=cross(d,f);double det=dot(e,p);if(fabs(det)<1e-12)continue;double k=1/det;V s=sub(o,t[i].a);double u=dot(s,p)*k;if(u<-1e-9||u>1+1e-9)continue;
 V q=cross(s,e);double w=dot(d,q)*k;if(w<-1e-9||u+w>1+1e-9)continue;double h=dot(f,q)*k;if(h>1e-6&&h<*best){*best=h;at=i;}}return at;}
static double lamp(V d,V l,double tight){double c=dot(d,l);return c>0?pow(c,tight):0;}
static V L[8];
static void env(V d,double *c){ // what is seen in a direction
 double side=.5+.5*tanh(1.7*(d.x*.9-d.y*.35)), up=.5+.5*d.y;
 static const double P[6][3][3]={{{.42,.20,1.0},{.12,.36,1.0},{.02,.74,1.0}},{{1.0,.16,.46},{1.0,.12,.36},{.92,.12,.58}},{{1.0,.84,.22},{1.0,.70,.10},{1.0,.52,.08}},{{1.0,.50,.12},{1.0,.24,.12},{.92,.08,.16}},{{.30,.08,.50},{.14,.06,.42},{.05,.12,.55}},{{.96,.92,1.0},{.84,.92,1.0},{.76,.88,1.0}}};const double*pink=P[W][0],*vio=P[W][1],*blue=P[W][2];
 for(int i=0;i<3;i++){double m=side<.5?pink[i]+(vio[i]-pink[i])*side*2:vio[i]+(blue[i]-vio[i])*(side-.5)*2; c[i]=m*(.20+.70*up);}
 double w=3.6*lamp(d,L[0],26)+2.8*lamp(d,L[1],34)+2.2*lamp(d,L[2],44)+2.2*lamp(d,L[7],40);
 double a=1.5*lamp(d,L[3],10),b=1.6*lamp(d,L[4],10),e=1.1*lamp(d,L[5],14),g=.9*lamp(d,L[6],22);
 for(int i=0;i<3;i++)c[i]+=w+a*(.25+.75*pink[i])+b*(.25+.75*blue[i])+e*(.5+.5*pink[i])+g*(.5+.5*blue[i]);}
static double chan(V o,V d,double ior,int ch){
 double h;int i=hit(o,d,&h,-1);if(i<0)return -1;int first=i; V p=add(o,mul(d,h)),n=t[i].n;double co=-dot(d,n);if(co<0){n=mul(n,-1);co=-co;}
 double r0=pow((1-ior)/(1+ior),2),F=r0+(1-r0)*pow(1-co,5),c[3];
 V r=add(d,mul(n,2*co));env(r,c);double out=F*c[ch]*1.25;
 double eta=1/ior,k=1-eta*eta*(1-co*co);V dir=add(mul(d,eta),mul(n,eta*co-sqrt(k)));double keep=1-F;
 double tint[3]={.985,.90,.99};
 for(int b=0;b<BN;b++){int j=hit(p,dir,&h,i);if(j<0)break;keep*=pow(tint[ch],h*2.2);p=add(p,mul(dir,h));V m=t[j].n;double ci=dot(dir,m);if(ci<0){m=mul(m,-1);ci=-ci;}
  double s=ior*ior*(1-ci*ci);if(s<1){double ct=sqrt(1-s),f=r0+(1-r0)*pow(1-ct,5);V q=add(mul(dir,ior),mul(m,ct-ior*ci));env(q,c);out+=keep*(1-f)*c[ch];keep*=f;if(keep<.02)break;}
  dir=sub(dir,mul(m,2*ci));i=j;}
 env(dir,c);out+=keep*c[ch]*.6;
 V f=t[first].n;if(f.z<0)f=mul(f,-1);double g=dot(f,unit(v(-.50,.62,.60)));  // the large faces, readable when small
 double hi=g>0?pow(g,3.2):0,lo=dot(f,unit(v(.55,-.70,.45)));lo=lo>.75?(lo-.75)*1.6:0;
 double hx2=pow(g>0?g:0,9);return out*(.85+.60*hi)+.45*hx2+.03-out*lo*.35;}
int main(int ac,char**av){W=atoi(av[4]);int S=atoi(av[1]),AA=3;
 double hx[]={0,.20,.55,.88,1.0,.84,.45},hy[]={.50,.80,.88,.68,.28,-.16,-.60};
 V o[18];if(ac>5){FILE*f=fopen(av[5],"r");double q[9];while(fscanf(f,"%lf %lf %lf %lf %lf %lf %lf %lf %lf",q,q+1,q+2,q+3,q+4,q+5,q+6,q+7,q+8)==9){V a=v(q[0],q[1],q[2]),b=v(q[3],q[4],q[5]),c=v(q[6],q[7],q[8]);t[nt++]=(T){a,b,c,unit(cross(sub(b,a),sub(c,a)))};}fclose(f);}
 else{int M=16;V o[16],r1[16],r2[16],b1[16],b2[16],in=v(0,0,-.05),top=v(0,0,.34),cul=v(0,0,-.78);
 for(int i=0;i<M;i++){double a=(i+.5)*2*M_PI/M,b=(i+1)*2*M_PI/M;o[i]=v(cos(a),sin(a),0);r1[i]=v(.86*cos(b),.86*sin(b),.20);r2[i]=v(.66*cos(a),.66*sin(a),.34);b1[i]=v(.70*cos(b),.70*sin(b),-.34);b2[i]=v(.30*cos(a),.30*sin(a),-.62);}
 for(int i=0;i<M;i++){int j=(i+1)%M;V G=v(0,0,.03),lo=v(0,0,-.03);V oa=add(o[i],G),ob=add(o[j],G),qa=add(o[i],lo),qb=add(o[j],lo);
  tri(oa,ob,r1[i],in);tri(ob,r1[i],r1[j],in);tri(r1[i],r2[i],r2[j],in);tri(r1[i],r1[j],r2[j],in);tri(r2[i],r2[j],top,in);
  tri(oa,ob,qa,in);tri(ob,qa,qb,in);tri(qa,qb,b1[i],in);tri(qb,b1[i],b1[j],in);tri(b1[i],b2[i],b2[j],in);tri(b1[i],b1[j],b2[j],in);tri(b2[i],b2[j],cul,in);}}
 L[0]=unit(v(-.45,.75,.62));L[1]=unit(v(.72,.30,.70));L[2]=unit(v(.10,-.60,.85));L[3]=unit(v(-.90,.05,-.25));L[4]=unit(v(.85,-.25,-.35));L[5]=unit(v(-.25,.70,-.65));L[6]=unit(v(.30,-.85,-.35));
 double tx=atof(av[2]),ty=atof(av[3]);L[7]=unit(v(-.80,-.35,.55));V fw=unit(v(tx,ty,-1)),rt=unit(cross(fw,v(0,1,0))),upv=cross(rt,fw);
 float *im=calloc(S*S*4,sizeof(float));double half=1.16;
 for(int y=0;y<S;y++)for(int x=0;x<S;x++){double s[4]={0};for(int q=0;q<AA*AA;q++){double px=((x+(q%AA+.5)/AA)/S*2-1)*half,py=(1-(y+(q/AA+.5)/AA)/S*2)*half;
   V og=add(add(mul(rt,px),mul(upv,py)),mul(fw,-4));double c[3];int ok=1;double io[3]={IO-.06,IO,IO+.08};for(int k=0;k<3;k++){c[k]=chan(og,fw,io[k],k);if(c[k]<0)ok=0;}
   if(ok){for(int k=0;k<3;k++){double e=c[k]*1.12;double sd=.5+.5*tanh(2.2*(px*.85-py*.55));static const double TT[6][2][3]={{{1.05,.72,1.30},{.50,1.0,1.35}},{{1.25,.68,.85},{1.15,.55,.90}},{{1.25,1.10,.55},{1.25,.90,.45}},{{1.3,.85,.55},{1.25,.55,.60}},{{.42,.24,.52},{.24,.24,.58}},{{1.25,1.2,1.25},{1.1,1.2,1.3}}};const double*T0=TT[W][0],*T1=TT[W][1];e=e*(T0[k]+(T1[k]-T0[k])*sd)*1.12+.05;s[k]+=e>6?6:e;}s[3]+=1;}}
  float *p=im+4*(y*S+x);for(int k=0;k<4;k++)p[k]=s[k]/(AA*AA);}
 fwrite(im,sizeof(float),S*S*4,stdout);return 0;}
