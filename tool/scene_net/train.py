import numpy as np,torch,sys,time
from net import *
torch.manual_seed(0); rng=np.random.default_rng(int(sys.argv[3]) if len(sys.argv)>3 else 0); torch.set_num_threads(3)
T=150; mins=float(sys.argv[1]); out=sys.argv[2]
S=list(np.load('speech.npy',allow_pickle=True)); PH=list(np.load('phone.npy',allow_pickle=True)); ST=np.load('stations.npy',allow_pickle=True).item()
M=[m[0] for m in np.load('music.npy',allow_pickle=True)]
def flat(l): 
    a=np.concatenate([x for x in l if len(x)>200]).astype(np.float32); return a
def nrm(l): return [x/(np.percentile(x.mean(1),90)+1e-9) for x in l]
hold=set(range(0,len(S),6)); Str=flat(nrm([x for i,x in enumerate(S)])); Ptr=flat(nrm([x for i,x in enumerate(PH)]))
Rv=flat(nrm(list(np.load('rev.npy',allow_pickle=True))))
AF=[ST[k] for k in ('radio-taranum','radio-ghazal','radio-boorjal','radio-srood','radio-afghan-beats','radio-meher','tv-amc','tv-kayhan') if k in ST]
Mg=flat(nrm(M)); Ma=flat(nrm(AF)); Sr=None
import os
if os.path.exists('pseudo.npz') and '--pseudo' in sys.argv:
    z=np.load('pseudo.npz'); Sr=z['speech']; Mr=z['music']; Xr=z['bed']; Ma=Mr
    print('pseudo',[len(a)//3000 for a in (Sr,Mr,Xr)],'min')
def take(A,n):
    i=rng.integers(0,len(A)-T,n); return np.stack([A[j:j+T] for j in i])
def seg(n,pfull=.65):
    k=np.ones((n,T),np.float32)
    for i in range(n):
        u=rng.random()
        if u>pfull:
            a=rng.integers(5,145)
            if rng.random()<.5: k[i,:a]=0
            else: k[i,a:]=0
    return k
def eq(n,db):
    # smooth random filter over the bands
    k=rng.normal(0,db,(n,5)); x=np.linspace(0,4,40); i=np.minimum(x.astype(int),3); f=x-i
    return 10**((k[:,i]*(1-f)+k[:,i+1]*f)/10)
def batch(n):
    ps,pm,pp=rng.random(n)<.58,rng.random(n)<.55,rng.random(n)<.3
    src=take(Str,n)
    w=rng.random(n)<.4; src[w]=take(Rv,n)[w]
    if Sr is not None:
        w=rng.random(n)<.45; src[w]=take(Sr,n)[w]
    pp&=ps; pt=take(Ptr,n); src[pp]=pt[pp]
    mus=take(Ma,n); w=rng.random(n)<.5; mus[w]=take(Mg,n)[w]
    src=src*eq(n,2)[:,None]; src[pp]=src[pp]; mus=mus*eq(n,2.5)[:,None]
    ks,km=seg(n)*ps[:,None],seg(n)*pm[:,None]
    snr=rng.uniform(-3,30,n); g=np.where(ps,10**(-snr/10),1)
    x=src*ks[:,:,None]+mus*(km*g[:,None])[:,:,None]
    # channel limit and noise floor
    lim=(rng.random(n)<.4); cut=rng.integers(31,40,n)
    for i in np.where(lim)[0]: x[i,:,cut[i]:]*=10**rng.uniform(-6,-2)
    nl=10**rng.uniform(-7,-1.6,n); x=x+nl[:,None,None]*eq(n,3)[:,None]*rng.chisquare(6,(n,T,40))/6
    c=slice(50,100); ys=ks[:,c].mean(1); ym=km[:,c].mean(1)
    y=np.stack([ys,ym,ys*pp],1); w=np.ones_like(y); w[:,0]=np.abs(ys-.5)*2; w[:,1]=np.abs(ym-.5)*2
    w[:,1]*=~((snr>22)&ps&(ym>0)); w[:,2]=ys*.9+.1*(ys==0)
    pass
    y=(y>.5).astype(np.float32)
    if Sr is not None:
        r=rng.random(n)<.12; b=take(Xr,n); x[r]=b[r]*eq(n,1.5)[r][:,None]; y[r]=[1,1,0]; w[r]=[1,1,.3]
    return torch.from_numpy(x.astype(np.float32)),torch.from_numpy(y),torch.from_numpy(w.astype(np.float32))
net=Net(); o=torch.optim.AdamW(net.parameters(),3e-3,weight_decay=1e-3); t0=time.time(); k=0; L=0
while (e:=(time.time()-t0)/60/mins)<1:
    for gg in o.param_groups: gg['lr']=3e-3*min(1,k/100+.02)*(1-e)+1e-5
    x,y,w=batch(256); l=(nn.functional.binary_cross_entropy_with_logits(net(norm(x)),y,reduction='none')*w).mean(); o.zero_grad(); l.backward(); o.step(); L=.98*L+.02*l.item() if k else l.item(); k+=1
    if k%300==0: print(k,round(L,4),flush=True)
net.eval(); torch.save(net.state_dict(),out)
with torch.no_grad(): 
    x,y,w=batch(4000); p=torch.sigmoid(net(norm(x)))
    for i,nme in enumerate(('speech','music','phone')):
        m=w[:,i]>.5; print(nme,'acc %.3f'%(((p[:,i]>.5)==(y[:,i]>.5))[m].float().mean()))
print(k,'steps',sum(a.numel() for a in net.parameters()),'params')
