import sys; sys.argv=['x','n2.pt']
from pred import *
S,M,X,H=[],[],[],[]
sp='radio-azadi-pashto radio-azadi radio-shariat radio-rta tv-afintl tv-amu tv-rta-news tv-rta radio-mashaal radio-taleemul-islam'.split()
mu='radio-taranum radio-ghazal radio-boorjal radio-srood radio-afghan-beats radio-meher tv-kayhan'.split()
def runs(mask,f,minlen=5):
    i=0
    while i<len(mask):
        j=i
        while j<len(mask) and mask[j]: j+=1
        if j-i>=minlen: yield f[i*25+50:(j-1)*25+100]
        i=max(j,i+1)
for n in sp+mu:
    x=np.fromfile(f'raw/{n}.raw',np.int16)/32768.; f=mel(x); p=P(x)
    db=10*np.log10(f.mean(1)+1e-12); W=np.stack([db[i:i+150] for i in range(0,len(db)-149,25)]); dyn=np.percentile(W,95,1)-np.percentile(W,8,1); lev=np.percentile(W,95,1)
    f=f/(np.percentile(f.mean(1),90)+1e-12)
    if n in sp:
        ok=lev>-95
        hard=(p[:,0]>.8)&(dyn>33)
        S+=list(runs((p[:,0]>.9)&(p[:,1]<.12)&ok,f)); H+=list(runs(hard&(p[:,1]>.3),f,3)); X+=list(runs((p[:,0]>.85)&(p[:,1]>.9)&(dyn<20),f,4)); M+=list(runs((p[:,0]<.05)&(p[:,1]>.95),f))
        print(n,'speech->bed doubtful',round(float((hard&(p[:,1]>.5)).mean()),2),'dyn med',round(float(np.median(dyn)),1))
    else: M+=list(runs(p[:,0]<(.7 if 'taran' in n else .35),f))
c=lambda l: np.concatenate(l).astype(np.float32) if l else np.zeros((200,40),np.float32)
np.savez('pseudo.npz',speech=c(S+H+H),music=c(M),bed=c(X)); print([len(c(a))//50 for a in (S,H,M,X)],'s')
