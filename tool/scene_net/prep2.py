import numpy as np,glob,soundfile as sf
from scipy.signal import fftconvolve
from multiprocessing import Pool
from feat import *
def rv(a):
    i,f=a; r=np.random.default_rng(i+99); x,sr=sf.read(f); x=x if x.ndim==1 else x.mean(1); x=x/(np.abs(x).max()+1e-9)*.5
    out=[]
    for k in range(2):
        t60=r.uniform(.25,2.2); n=int(t60*SR); t=np.arange(n)/SR; h=r.normal(size=n)*10**(-3*t/t60); h=np.cumsum(h)*.02+h if r.random()<.5 else h
        h/=np.sqrt((h**2).sum()); wet=10**(r.uniform(-16,1)/20); d=int(r.uniform(.005,.12)*SR)
        y=x+wet*np.concatenate([np.zeros(d),fftconvolve(x,h)])[:len(x)]
        if r.random()<.3: # echo of a hall's loudspeakers
            e=int(r.uniform(.12,.4)*SR); y[e:]+=r.uniform(.2,.6)*y[:-e]
        out.append(mel(y))
    return np.concatenate(out)
if __name__=='__main__':
    with Pool(4) as p: s=p.map(rv,list(enumerate(sorted(glob.glob('../d8/dev/*.wav')))))
    np.save('rev.npy',np.array(s,object),allow_pickle=True)
