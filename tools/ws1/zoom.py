"""zoom.py in.png out.png x y w h factor: cuts a part out and makes it larger."""
import struct, sys, zlib
def read(path):
    d=open(path,'rb').read(); at=8; idat=b''
    while at<len(d):
        n,t=struct.unpack('>I4s',d[at:at+8]); body=d[at+8:at+8+n]; at+=12+n
        if t==b'IHDR': w,h,bits,kind=struct.unpack('>IIBB',body[:10])
        if t==b'IDAT': idat+=body
    c={0:1,2:3,4:2,6:4}[kind]; raw=zlib.decompress(idat); rows=[]; prev=bytearray(w*c); at=0
    for y in range(h):
        f=raw[at]; line=bytearray(raw[at+1:at+1+w*c]); at+=1+w*c
        for i in range(w*c):
            a=line[i-c] if i>=c else 0; b=prev[i]; q=prev[i-c] if i>=c else 0
            if f==1: line[i]=(line[i]+a)&255
            elif f==2: line[i]=(line[i]+b)&255
            elif f==3: line[i]=(line[i]+(a+b)//2)&255
            elif f==4:
                p=a+b-q; pa,pb,pc=abs(p-a),abs(p-b),abs(p-q)
                line[i]=(line[i]+(a if pa<=pb and pa<=pc else b if pb<=pc else q))&255
        rows.append([bytes(line[i*c:i*c+3]) if c>=3 else bytes([line[i*c]]*3) for i in range(w)]); prev=line
    return w,h,rows
def write(path,rows):
    w,h=len(rows[0]),len(rows); raw=b''.join(b'\0'+b''.join(r) for r in rows)
    ch=lambda t,b: struct.pack('>I',len(b))+t+b+struct.pack('>I',zlib.crc32(t+b))
    open(path,'wb').write(b'\x89PNG\r\n\x1a\n'+ch(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+ch(b'IDAT',zlib.compress(raw))+ch(b'IEND',b''))
if __name__=='__main__':
    x,y,w,h,f=map(int,sys.argv[3:8]); _,_,rows=read(sys.argv[1])
    write(sys.argv[2],[[rows[j//f+y][i//f+x] for i in range(w*f)] for j in range(h*f)])
