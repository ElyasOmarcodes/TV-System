import numpy as np
SR,HOP,NB=16000,320,40
W=0.5-0.5*np.cos(2*np.pi*np.arange(HOP)/(HOP-1))
def melbank():
    m=lambda f:2595*np.log10(1+f/700); im=lambda x:700*(10**(x/2595)-1)
    e=im(np.linspace(m(60),m(7900),NB+2)); f=np.arange(257)*SR/512; B=np.zeros((NB,257))
    for i in range(NB):
        B[i]=np.maximum(0,np.minimum((f-e[i])/(e[i+1]-e[i]),(e[i+2]-f)/(e[i+2]-e[i+1])))
        if B[i].sum()==0: B[i,int(round(e[i+1]/(SR/512)))]=1
        B[i]/=B[i].sum()
    return B
B=melbank().astype(np.float32)
def mel(x):
    x=np.asarray(x,np.float32); n=len(x)//HOP
    S=np.abs(np.fft.rfft(x[:n*HOP].reshape(n,HOP)*W,512))**2
    return (S.astype(np.float32)@B.T)
