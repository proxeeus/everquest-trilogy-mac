import struct,sys,os
def rva2off(secs,rva):
    for n,vs,va,rs,ro,ch in secs:
        if va<=rva<va+max(vs,rs): return rva-va+ro
    return None
def cstr(d,o): return d[o:d.index(b'\0',o)].decode('latin1')
for p in sys.argv[1:]:
    d=open(p,'rb').read()
    e=struct.unpack_from('<I',d,0x3c)[0]
    mach,ns,ts,_,_,osz,ch=struct.unpack_from('<HHIIIHH',d,e+4)
    o=e+24
    magic,lmaj,lmin,codesz=struct.unpack_from('<HBBI',d,o)
    ep,=struct.unpack_from('<I',d,o+16); base,=struct.unpack_from('<I',d,o+28)
    ndd,=struct.unpack_from('<I',d,o+92)
    dd=[struct.unpack_from('<II',d,o+96+8*i) for i in range(ndd)]
    import datetime
    print('=====',os.path.basename(p),'machine',hex(mach),'linker %d.%d'%(lmaj,lmin),'ts',datetime.datetime.utcfromtimestamp(ts),'base',hex(base),'ep',hex(ep))
    secs=[]
    for i in range(ns):
        s=o+osz+40*i
        n=d[s:s+8].rstrip(b'\0').decode('latin1'); vs,va,rs,ro=struct.unpack_from('<IIII',d,s+8); c,=struct.unpack_from('<I',d,s+36)
        secs.append((n,vs,va,rs,ro,c)); print('  %-8s vsize=%8d rva=%#x raw=%8d flags=%#x'%(n,vs,va,rs,c))
    print('  dirs: reloc',dd[5],'debug',dd[6],'rich','yes' if b'Rich' in d[:e] else 'no')
    if b'Rich' in d[:e]:
        r=d.index(b'Rich'); k,=struct.unpack_from('<I',d,r+4)
        q=r-8; L=[]
        while True:
            a,b=struct.unpack_from('<II',d,q); a^=k;b^=k
            if a==0x536e6144 or q<0x40: break
            if a: L.append('prod=%d build=%d x%d'%(a>>16,a&0xffff,b))
            q-=8
        print('  rich:',L)
    if dd[1][0]:
        q=rva2off(secs,dd[1][0])
        while True:
            ilt,_,_,nm,iat=struct.unpack_from('<IIIII',d,q); q+=20
            if not nm: break
            t=rva2off(secs,ilt or iat); L=[]
            while True:
                v,=struct.unpack_from('<I',d,t); t+=4
                if not v: break
                L.append('#%d'%(v&0xffff) if v>>31 else cstr(d,rva2off(secs,v)+2))
            print('  import',cstr(d,rva2off(secs,nm)),len(L),' '.join(L))
    if dd[0][0]:
        x=rva2off(secs,dd[0][0]); nn,=struct.unpack_from('<I',d,x+24); an,=struct.unpack_from('<I',d,x+32)
        L=[cstr(d,rva2off(secs,struct.unpack_from('<I',d,rva2off(secs,an)+4*i)[0])) for i in range(nn)]
        print('  exports',nn,' '.join(L[:60]))
