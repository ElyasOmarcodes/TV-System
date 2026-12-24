import sys; sys.argv=['x','n1.pt']
from pred import *
S,M,X=[],[],[]
sp='radio-azadi-pashto radio-azadi radio-shariat radio-rta tv-afintl tv-amu tv-rta-news tv-rta'.split()
mu='radio-taranum radio-ghazal radio-boorjal radio-srood radio-afghan-beats radio-meher tv-amc tv-kayhan'.split()
import os
def runs(mask,f,minlen=5):
    i=0
    while i<len(mask):
        j=i
        while j<len(mask) and mask[j]: j+=1
        if j-i>=minlen: yield f[i*25+50:(j-1)*25+100] # centres only
        i=max(j,i+1)
for n in sp+mu:
    fn=f'raw/{n}.raw'
    if not os.path.exists(fn): continue
    x=np.fromfile(fn,np.int16)/32768.; f=mel(x); f=f/(np.percentile(f.mean(1),90)+1e-12); p=P(x)
    if n in sp:
        S+=list(runs((p[:,0]>.9)&(p[:,1]<.12),f)); X+=list(runs((p[:,0]>.9)&(p[:,1]>.9)&(p[:,2]<.3),f)); M+=list(runs((p[:,0]<.05)&(p[:,1]>.95),f))
    else: M+=list(runs(p[:,0]<(.7 if 'taran' in n else .35),f))
np.savez('pseudo.npz',speech=np.concatenate(S).astype(np.float32),music=np.concatenate(M).astype(np.float32),bed=np.concatenate(X).astype(np.float32))
