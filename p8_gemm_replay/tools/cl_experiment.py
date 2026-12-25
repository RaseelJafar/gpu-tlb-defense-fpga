import sys,json,heapq; sys.path.insert(0,'tools')
from p8model import *
from tlbmodel import TLB
def closed(E,K,k,lat=None,victim=1):
    t=TLB(); ep=0; pend={}; q=[]; walks=0; have=False; act=0; rot=0; fl=0; wr=0
    # static walk latency per L: match L to next F with same VA
    lats=[]; openL={}
    for c,kd,p,s,v in E:
        kd=chr(kd)
        if kd=='L': openL.setdefault(v,[]).append(c)
        elif kd=='F' and openL.get(v): lats.append(c-openL[v].pop(0))
    L=lat or (sorted(lats)[len(lats)//2] if lats else 100)
    def drain(now):
        nonlocal q
        while q and q[0][0]<=now:
            c,v,p=heapq.heappop(q); r=(v>>20)&((1<<27)-1); su=(v>>16)&15
            t.access(kset(r,K[ep if p==victim else 0]),p,r,su); pend.pop((p,v),None)
    for c,kd,p,s,v in E:
        kd=chr(kd); drain(c)
        if kd in 'HLM':
            r=(v>>20)&((1<<27)-1); su=(v>>16)&15; st=kset(r,K[ep if p==victim else 0])
            if (p,v) in pend: continue
            w=t.ways[st]; m=[i for i in range(8) if w[i] and w[i][0]==p and w[i][1]==r and (w[i][2]>>su)&1]
            if m: t.access(st,p,r,su)
            else:
                walks+=1; wr+=1; pend[(p,v)]=1; heapq.heappush(q,(c+L,v,p))
        elif kd=='R':
            if wr: have=True
            wr=0
            if k and have and s==1:
                act+=1
                if act%k==0: ep+=1; fl+=t.flush(victim); rot+=1
    return walks,rot,fl,L
K=load_keys('vectors/epoch_keys.csv'); E=load_events(sys.argv[1])
for k in [0,1,2,4,8]: print(k,closed(E,K,k))
