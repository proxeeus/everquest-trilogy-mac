"""Look for repeats, gaps and jumps in what the mixer played (44.1 kHz stereo float32)."""
import sys,array,math
a=array.array('f'); a.frombytes(open(sys.argv[1],'rb').read()); L=a[0::2]; n=len(L); st=int(float(sys.argv[2])*44100) if len(sys.argv)>2 else 0; L=L[st:]; n=len(L); print('seconds %.1f'%(n/44100))
# jumps: second difference far above the local level
B=256; j=[]; 
for i in range(0,n-B,B):
    w=L[i:i+B]; e=math.sqrt(sum(x*x for x in w)/B)+1e-6; d=[abs(w[k+1]-w[k]) for k in range(B-1)]; m=max(d); md=sorted(d)[B//2]+1e-6
    if m>0.02 and m>25*md: j.append((i+d.index(m),m))
print('sudden jumps',len(j),[round(x[0]/44100,3) for x in j[:24]])
# exact repeats: hash windows of 64 samples at every 1 sample start vs dictionary of aligned windows
D={}; rep={}
for i in range(0,n-64,64): 
    k=tuple(round(x,6) for x in L[i:i+64])
    if max(map(abs,k))>0.003: D.setdefault(k,[]).append(i)
c=sum(len(v)-1 for v in D.values()); lag={}
for v in D.values():
    for x,y in zip(v,v[1:]): lag[y-x]=lag.get(y-x,0)+1
print('repeated blocks',c,'of',n//64,'lags',sorted(lag.items(),key=lambda x:-x[1])[:6])
# flat runs
z=0;g=[]
for i,x in enumerate(L):
    if abs(x)<1e-7: z+=1
    else:
        if z>200: g.append((round((i-z)/44100,3),z))
        z=0
print('silent gaps',len(g),g[:12])
# differences of odd (interpolated) samples show the source rate: compare with the midpoint
