import pickle,glob
from allinea import *
from prova import lrc
S=Sillabe('para');D=[]
for p in sorted(glob.glob('lp/*.pkl')):
    d=pickle.load(open(p,'rb'));L=[x for x in lrc(d['testo'] or '') if norm(x[1])]
    if L: D.append((p[3:20],d,L))
def st(LP,r):
    a=[x for x in allinea(LP,r,S) if x];c=np.array([x[2] for x in a]);du=np.array([x[1]-x[0] for x in a]);n=np.array([len(norm(q)) for q in r if norm(q)])
    return c.mean(),np.median(c),np.mean(c>-6),np.mean(du/n<.1)
giu=[];sba=[]
for i,(n,d,L) in enumerate(D):
    for k in('para','p_voce'):
        if k not in d: continue
        g=st(d[k],[x[1] for x in L]);w=[st(d[k],[x[1] for x in D[j][2]]) for j in(( i+3)%len(D),(i+7)%len(D))]
        print('%-18s %-7s GIUSTO %.1f med %.1f buone %.2f schiacciate %.2f | SBAGLIATI '%((n,k)+g),' / '.join('%.1f %.1f %.2f %.2f'%x for x in w))
# righe dubbie
for so in(-99,-12,-10,-9,-8,-7):
    E=[]
    for n,d,L in D:
        if L[0][0] is None or 'ever' in n: continue
        a=allinea(d['para'],[x[1] for x in L],S);t=np.array([x[0] for x in a]);ok=np.array([x[2]>so for x in a]);i=np.arange(len(t))
        u=np.interp(i,i[ok],t[ok]);e=u-np.array([x[0] for x in L]);E.append(e-.33)
    E=np.concatenate(E);print(so,*['%.1f%%'%(100*np.mean(abs(E)<=q)) for q in(.3,.6,1,2)])
