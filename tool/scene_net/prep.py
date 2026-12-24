import numpy as np,glob,os,io,subprocess,soundfile as sf,pyarrow.parquet as pq,sys
from scipy.signal import butter,sosfiltfilt,resample_poly
from multiprocessing import Pool
from feat import *
rng=np.random.default_rng(1)
def phone(x,seed):
    r=np.random.default_rng(seed); lo,hi=r.uniform(180,380),r.uniform(2900,3700)
    y=sosfiltfilt(butter(r.integers(3,7),[lo,hi],'band',fs=SR,output='sos'),x)
    y=y/(np.abs(y).max()+1e-6); y=np.tanh(y*r.uniform(1,3.5)) # overdriven line
    if r.random()<.7:
        z=resample_poly(y,1,2); mu=255; q=np.sign(z)*np.log1p(mu*np.abs(np.clip(z,-1,1)))/np.log1p(mu); L=r.choice([15,31,63,127]); q=np.round(q*L)/L
        z=np.sign(q)*((1+mu)**np.abs(q)-1)/mu; y=resample_poly(z,2,1)[:len(x)]
        y=sosfiltfilt(butter(8,min(3950,hi+300),fs=SR,output='sos'),y)
    return (y+r.normal(0,10**r.uniform(-4.5,-2.8),len(y))*(r.random()<.3))*.3
def sp(a):
    i,f=a; x,sr=sf.read(f); x=x if x.ndim==1 else x.mean(1); x=x/(np.abs(x).max()+1e-9)*.5
    return mel(x),mel(phone(x,i))
def mu(b):
    try: x,sr=sf.read(io.BytesIO(b))
    except Exception: return None
    x=x if x.ndim==1 else x.mean(1); x=resample_poly(x,320,441) if sr==44100 else resample_poly(x,160,sr//100); return mel(x)
def raw(f): return os.path.basename(f)[:-4],mel(np.fromfile(f,np.int16)/32768.)
if __name__=='__main__':
    with Pool(4) as p:
        s=p.map(sp,list(enumerate(sorted(glob.glob('../d8/dev/*.wav')))))
        r=dict(p.map(raw,[f for f in glob.glob('raw/*.raw') if os.path.getsize(f)>1e6 and f[4:-4] in open('rec1.txt').read().split()]))
        t=pq.read_table('dl/genres.parquet'); g=t['genre'].to_pylist(); a=[x['bytes'] for x in t['audio'].to_pylist()]
        m=p.map(mu,a,chunksize=10)
    np.save('speech.npy',np.array([x[0] for x in s],object),allow_pickle=True); np.save('phone.npy',np.array([x[1] for x in s],object),allow_pickle=True)
    np.save('stations.npy',r,allow_pickle=True); np.save('music.npy',np.array([(x,k) for x,k in zip(m,g) if x is not None],object),allow_pickle=True)
    print(len(s),sum(len(x[0]) for x in s)/50/60,'min speech',len(m),sum(len(x) for x in m if x is not None)/3000,'min music',len(r))
