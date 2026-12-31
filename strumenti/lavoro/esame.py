import pickle,glob,sys,numpy as np
from allinea import *
from prova import lrc
SS={'mix':Sillabe(),'para':Sillabe('para'),'small':Sillabe('small')};SS['voce']=SS['mix']
tot={}
for p in sorted(glob.glob('lp/*.pkl')):
    d=pickle.load(open(p,'rb'));L=lrc(d['testo'] or '')
    if not L: print(p,'senza testo');continue
    sy=L[0][0] is not None;L=[x for x in L if norm(x[1])];r=[x[1] for x in L]
    for k in('voce','mix','para','small'):
        if k not in d: continue
        a=allinea(d[k],r,SS[k]);
        if not sy: print('%-34s %s righe %d conf %.2f'%(p[3:36],k,len(r),np.mean([z[2] for z in a if z])));continue
        e=np.array([a[i][0]-L[i][0] for i in range(len(L)) if a[i]]);m=np.median(e);c=np.array([z[2] for z in a if z])
        tot.setdefault(k,[]).append(e-m)
        print('%-34s %-4s righe %3d scarto mediano %+.2f  entro .3s %3d%%  .6s %3d%%  1s %3d%%  conf %.2f'%(p[3:36],k,len(r),m,*[100*np.mean(abs(e-m)<=q) for q in(.3,.6,1)],c.mean()))
for k,v in tot.items(): v=np.concatenate(v);print(k,'TOTALE',len(v),*['%d%%'%(100*np.mean(abs(v)<=q)) for q in(.3,.6,1,2)])
