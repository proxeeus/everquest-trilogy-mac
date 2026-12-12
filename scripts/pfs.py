"""pfs.py <archive.pfs|.s3d> [name...]: list an EverQuest archive, or write the named files to the current folder"""
import sys,struct,zlib
def read(fn):
    d=open(fn,'rb').read(); dirp,mag,ver=struct.unpack_from('<I4sI',d,0); n,=struct.unpack_from('<I',d,dirp); E=[struct.unpack_from('<III',d,dirp+4+12*i) for i in range(n)]
    def data(o,size):
        out=b''
        while len(out)<size: c,u=struct.unpack_from('<II',d,o); out+=zlib.decompress(d[o+8:o+8+c]); o+=8+c
        return out
    names=[]; files=[]
    for crc,o,s in E:
        if crc==0x61580AC9:
            b=data(o,s); k,=struct.unpack_from('<I',b,0); p=4
            for _ in range(k): l,=struct.unpack_from('<I',b,p); names.append(b[p+4:p+4+l-1].decode('latin1')); p+=4+l
        else: files.append((o,s))
    files.sort(); return {nm:(lambda f=f: data(*f)) for nm,f in zip(names,files)}, dict(zip(names,[f[1] for f in files]))
if __name__=='__main__':
    F,S=read(sys.argv[1])
    for n in sys.argv[2:]: open(n,'wb').write(F[n]())
    if len(sys.argv)==2: print('\n'.join('%8d %s'%(S[n],n) for n in sorted(S)))
