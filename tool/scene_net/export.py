import torch,struct,base64,sys,numpy as np
from net import *
net=Net(); net.load_state_dict(torch.load(sys.argv[1])); s=net.state_dict(); out=bytes([5])
def lay(w,b,stride):
    global out
    o,i,k=w.shape; w=w.permute(0,2,1).reshape(o,-1).numpy(); out+=struct.pack('<HHBB',o,i,k,stride)
    for r,bb in zip(w,b.numpy()):
        sc=max(np.abs(r).max()/127,1e-9); out+=struct.pack('<ff',bb,sc)+np.round(r/sc).astype(np.int8).tobytes()
for n in 'abc': lay(s[n+'.weight'],s[n+'.bias'],2)
for n in 'de': lay(s[n+'.weight'][:,:,None],s[n+'.bias'],1)
t=base64.b64encode(out).decode()
open(sys.argv[2],'w').write("/// The weights of [SceneNet], made by tool/scene_net/export.py.\nconst sceneWeights =\n"+'\n'.join("    '%s'"%t[i:i+140] for i in range(0,len(t),140))+";\n"); print(len(out),len(t))
