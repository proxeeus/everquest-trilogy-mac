"""crop.py <in.bmp> <x> <y> <w> <h> <zoom> <out.png>: enlarge part of a 24 or 32 bit screenshot, pixel for pixel"""
import sys,struct,zlib
p,x,y,w,h,z,o=sys.argv[1],*map(int,sys.argv[2:7]),sys.argv[7]; d=open(p,'rb').read(); off,=struct.unpack_from('<I',d,10); W,H=struct.unpack_from('<ii',d,18); bpp,=struct.unpack_from('<H',d,28); B=bpp//8; st=(W*B+3)&~3
def px(i,j): r=(abs(H)-1-j) if H>0 else j; q=off+r*st+i*B; return bytes((d[q+2],d[q+1],d[q]))
rows=b''
for j in range(h):
    r=b''.join(px(x+i,y+j)*z for i in range(w)); rows+=(b'\0'+r)*z
c=lambda t,b: struct.pack('>I',len(b))+t+b+struct.pack('>I',zlib.crc32(t+b))
open(o,'wb').write(b'\x89PNG\r\n\x1a\n'+c(b'IHDR',struct.pack('>IIBBBBB',w*z,h*z,8,2,0,0,0))+c(b'IDAT',zlib.compress(rows))+c(b'IEND',b''))
