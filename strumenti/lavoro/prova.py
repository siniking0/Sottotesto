import sys,glob,os,re,time,numpy as np,pickle
from allinea import *
import mutagen
def testo(p):
    m=mutagen.File(p);t=m.tags or {}
    for k in t.keys():
        if k.startswith('USLT') : return t[k].text
        if k in('©lyr','lyrics','LYRICS'): return t[k][0]
def lrc(s):
    r=[]
    for l in s.replace('\r','\n').split('\n'):
        a=re.match(r'((?:\[\d+:\d+(?:[.:]\d+)?\])+)(.*)',l.strip())
        if a:
            for m in re.finditer(r'\[(\d+):(\d+)(?:[.:](\d+))?\]',a[1]): r.append((int(m[1])*60+int(m[2])+float('0.'+(m[3] or '0')),a[2].strip()))
        elif l.strip() and not re.match(r'\[\w+:',l): r.append((None,l.strip()))
    return sorted(r,key=lambda x:x[0]) if all(x[0] is not None for x in r) else r
if __name__=='__main__':
    V=Voce();S=Sillabe();os.makedirs('lp',exist_ok=True)
    files=[f for f in glob.glob('/mnt/user-data/uploads/Musica con testi/**/*',recursive=True) if f.endswith(('.mp3','.m4a'))]
    for f in sorted(files):
        n=os.path.basename(f);q='lp/'+n+'.pkl'
        if not os.path.exists(q):
            t0=time.time();x=audio(f);v=V(x);t1=time.time()
            import librosa
            d={'dur':x.shape[1]/44100,'testo':testo(f)}
            for k,y in(('voce',v),('mix',x)): d[k]=S(librosa.resample(y.mean(0),orig_sr=44100,target_sr=16000))
            d['rms']=np.sqrt((v.mean(0)[:x.shape[1]//1764*1764].reshape(-1,1764)**2).mean(1))
            pickle.dump(d,open(q,'wb'));print(n,'durata %.0f separo %.0fs sillabe %.0fs'%(d['dur'],t1-t0,time.time()-t1),(d['testo'] or '')[:40].replace('\n','|'),flush=True)
