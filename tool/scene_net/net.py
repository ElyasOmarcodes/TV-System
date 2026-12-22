import torch,torch.nn as nn
class Net(nn.Module):
    def __init__(s,c=48):
        super().__init__()
        s.a=nn.Conv1d(40,c,5,stride=2); s.b=nn.Conv1d(c,c,5,stride=2); s.c=nn.Conv1d(c,c,3,stride=2,dilation=1); s.d=nn.Linear(2*c,32); s.e=nn.Linear(32,3); s.drop=nn.Dropout(.2)
    def forward(s,x): # x: B,40,150 (ln power, window mean removed)
        x=torch.relu(s.a(x)); x=torch.relu(s.b(x)); x=torch.relu(s.c(x))
        h=torch.cat([x.mean(2),x.amax(2)],1); return s.e(s.drop(torch.relu(s.d(h))))
def norm(P): # P: B,T,40 power -> B,40,T
    x=torch.log(P+1e-9); m=x.mean((1,2),keepdim=True); x=torch.maximum(x-m,torch.tensor(-10.)); return (x/3).transpose(1,2)
