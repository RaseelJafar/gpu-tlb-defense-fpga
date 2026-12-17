import json, sys, pandas as pd
names=["pref","smis","amis","runs","benf","atkf","afif","benany","ben60","atklat","afilat","bins","dmax","davg"]
exp=json.load(open('rom/expected.json')); er=pd.read_csv('rom/expected_runs.csv')
key={"normal":"normal","nomean":"nomean","hpoff":"hpoff","hpoff+nomean":"hpoff+nomean","period19":"period19",
     "period19+nomean":"period19+nomean","period19+hpoff":"period19+hpoff","all3":"period19+hpoff+nomean","normal_again":"normal"}
emap=dict(pref="prefixes",smis="score_mism",amis="alarm_mism",runs="runs",benf="ben_final",atkf="atk_final",afif="atkf_final",
          benany="ben_any",ben60="ben_any60",atklat="atk_lat_sum",afilat="atkf_lat_sum",bins="bins")
recs=[]
for l in open(sys.argv[1]):
    if l.startswith('#'): continue
    lab,src,h=l.split(); v=int(h,16)
    c={n:(v>>(24*i))&0xFFFFFF for i,n in enumerate(names)}
    c["cyc"]=(v>>336)&0xFFFFFFFF; c["sig"]=(v>>368)&0xFFFFFFFF
    rr=(v>>400)&((1<<53)-1); st=v>>453
    flags=dict(done=st&1,pass_=(st>>1)&1,fail=(st>>2)&1,busy=(st>>3)&1,flt=(st>>4)&7,rc=(st>>8)&0xFF)
    if lab.startswith('run'):
        i=int(lab[3:]); recs.append(dict(run=i,first=rr&127,first60=(rr>>7)&127,final_alarm=(rr>>14)&1,final_score=(rr>>15)&0x7FFFFFFF,rounds=rr>>46))
        continue
    e=exp[key[lab]]
    diffs={k:(c[k],e[emap[k]]) for k in emap if c[k]!=(e[emap[k]]&0xFFFFFF)}
    if c["sig"]!=e["sig"]: diffs["sig"]=(hex(c["sig"]),hex(e["sig"]))
    print(f"{lab:16s} pass={flags['pass_']} fail={flags['fail']} flt={flags['flt']} smis={c['smis']} amis={c['amis']} sig={c['sig']:08X} cyc={c['cyc']} dmax={c['dmax']} davg={c['davg']} diffs={diffs}")
b=pd.DataFrame(recs); m=er.merge(b,on='run',suffixes=('','_b'))
print("run records:",len(b),"field mismatches:",sum((m[k]!=m[k+'_b']).sum() for k in ['first','first60','final_alarm','final_score','rounds']))
