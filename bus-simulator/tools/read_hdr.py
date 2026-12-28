"""Reads Radiance .hdr panoramas into linear float RGB."""
import numpy as np
def read(p):
    b=open(p,'rb').read(); i=b.index(b'\n\n')+2; j=b.index(b'\n',i); _,H,_,W=b[i:j].split(); H,W=int(H),int(W); d=np.frombuffer(b,np.uint8,offset=j+1); out=np.empty((H,4,W),np.uint8); k=0
    for y in range(H):
        assert d[k]==2 and d[k+1]==2; k+=4
        for c in range(4):
            x=0
            while x<W:
                n=int(d[k]); k+=1
                if n>128: out[y,c,x:x+n-128]=d[k]; k+=1; x+=n-128
                else: out[y,c,x:x+n]=d[k:k+n]; k+=n; x+=n
    o=out.transpose(0,2,1).astype(np.float32); return o[...,:3]*np.exp2(o[...,3:]-136)
