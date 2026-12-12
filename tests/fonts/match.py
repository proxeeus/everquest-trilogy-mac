"""match.py <screenshot.bmp>: chat lines of a Windows screenshot (800x600, full-screen view) against this renderer.
The lines in `tests` must be in the picture."""
import struct,subprocess,sys
R=sys.argv[1]; d=open(R,'rb').read(); off,=struct.unpack_from('<I',d,10); W,H=struct.unpack_from('<ii',d,18); B=struct.unpack_from('<H',d,28)[0]//8; st=(W*B+3)&~3
def px(x,y): q=off+(H-1-y)*st+x*B; return d[q+2],d[q+1],d[q]
A='/System/Library/Fonts/Supplemental/Arial.ttf'
def render(p,t):
    o=subprocess.run([__file__.rsplit('/',1)[0]+'/rend',A,str(p),t],capture_output=True,text=True).stdout.splitlines(); r=[l for l in o[1:]]; ys=[i for i,l in enumerate(r) if '1' in l]; r=r[min(ys):max(ys)+1]; xs=[l.index('1') for l in r if '1' in l]; a=min(xs); b=max(l.rindex('1') for l in r if '1' in l); return [l[a:b+1] for l in r]
tests=[('Your GM flag prevents you from fizzling.',lambda c:min(c)>=225),('You begin casting Yaulp III.',lambda c:c[2]>=110 and c[0]<40 and c[1]<40),('Your GM flag allows you to always see your targets\' buffs.',lambda c:min(c)>=225),('Taking a screenshot...',lambda c:c[0]>=225 and c[1]>=225 and c[2]<60)]
for t,ink in tests:
    best=None
    for p in range(9,16):
        g=render(p,t); h=len(g); w=len(g[0]); on=[(i,j) for j in range(h) for i in range(w) if g[j][i]=='1']
        for y in range(412,590-h):
            for x in range(126,150):
                # quick reject on a few pixels
                miss=0
                for k in range(0,len(on),max(1,len(on)//40)):
                    i,j=on[k]
                    if not ink(px(x+i,y+j)): miss+=1
                if miss>14: continue
                bad=sum(1 for j in range(h) for i in range(w) if (g[j][i]=='1')!=ink(px(x+i,y+j)))
                if best is None or bad<best[0]: best=(bad,p,x,y,len(on),w,h)
    print(t[:34].ljust(34),'best ppem %s at %s,%s: %s of %s pixels differ (ink %s)'%(best[1],best[2],best[3],best[0],best[5]*best[6],best[4]) if best else 'no match')
