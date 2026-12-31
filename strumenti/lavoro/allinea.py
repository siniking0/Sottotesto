import numpy as np, onnxruntime as ort, subprocess, re, unicodedata, sys, os
import kaldi_native_fbank as knf
M=os.path.join(os.path.dirname(os.path.abspath(__file__)),'m')
def audio(p,sr=44100):
    b=subprocess.run(['ffmpeg','-v','error','-i',p,'-ac','2','-ar',str(sr),'-f','f32le','-'],capture_output=True).stdout
    return np.frombuffer(b,'<f4').reshape(-1,2).T.copy()
# --- voce separata dalla base (MDX)
class Voce:
    N,HOP,F,T=6144,1024,3072,256
    def __init__(s): s.o=ort.InferenceSession(M+'/UVR-MDX-NET-Voc_FT.onnx',providers=['CPUExecutionProvider']); s.w=np.hanning(s.N+1)[:-1].astype('f4')
    def stft(s,x):
        x=np.pad(x,((0,0),(s.N//2,s.N//2)),mode='reflect');n=1+(x.shape[1]-s.N)//s.HOP
        i=np.arange(s.N)[None]+s.HOP*np.arange(n)[:,None]
        return np.fft.rfft(x[:,i]*s.w,axis=-1)[...,:s.F].astype('c8')
    def istft(s,S,L):
        S=np.concatenate([S,np.zeros(S.shape[:2]+(s.N//2+1-s.F,),'c8')],-1);f=np.fft.irfft(S,s.N,axis=-1)*s.w
        n=S.shape[1];y=np.zeros((2,s.N+s.HOP*(n-1)),'f4');w=np.zeros(y.shape[1],'f4')
        for k in range(n): y[:,k*s.HOP:k*s.HOP+s.N]+=f[:,k];w[k*s.HOP:k*s.HOP+s.N]+=s.w**2
        return (y/np.maximum(w,1e-8))[:,s.N//2:s.N//2+L]
    def __call__(s,x):
        c=s.HOP*(s.T-1);tr=s.N//2;g=c-2*tr;L=x.shape[1];p=np.pad(x,((0,0),(tr,tr+g+c)));o=np.zeros((2,0),'f4')
        for st in range(0,L,g):
            S=s.stft(p[:,st:st+c]);z=np.stack([S[0].real,S[0].imag,S[1].real,S[1].imag]).transpose(0,2,1)[None].astype('f4');z[:,:,:3]=0
            r=s.o.run(None,{'input':z})[0][0].transpose(0,2,1)
            y=s.istft(np.stack([r[0]+1j*r[1],r[2]+1j*r[3]]).astype('c8'),c);o=np.concatenate([o,y[:,tr:c-tr]],1)
        return o[:,:L]
# --- sillabe
class Sillabe:
    D={'large':'sherpa-onnx-nemo-ctc-en-conformer-large','small':'sherpa-onnx-nemo-ctc-en-conformer-small','para':'sherpa-onnx-nemo-parakeet_tdt_ctc_110m-en-36000-int8'}
    def __init__(s,nome='large'):
        d=M+'/'+s.D[nome]+'/';s.sub=8 if nome=='para' else 4;s.sec=.01*s.sub
        s.o=ort.InferenceSession(d+'model.int8.onnx',providers=['CPUExecutionProvider'])
        s.tok={};
        for l in open(d+'tokens.txt',encoding='utf8'): a,b=l.split();s.tok[a]=int(b)
        s.blk=max(s.tok.values());s.max=max(map(len,s.tok))
        g={}
        for a,b in s.tok.items(): g.setdefault(a.lower(),[]).append(b)
        s.alt=[g[a.lower()] for a,b in sorted(s.tok.items(),key=lambda x:x[1])]
    def __call__(s,x16):
        o=knf.FbankOptions();o.frame_opts.dither=0;o.frame_opts.snip_edges=False;o.frame_opts.samp_freq=16000;o.mel_opts.num_bins=80
        def feat(x):
            b=knf.OnlineFbank(o);b.accept_waveform(16000,(x*32768).tolist());b.input_finished();return np.stack([b.get_frame(i) for i in range(b.num_frames_ready)])
        F=feat(x16);F=(F-F.mean(0))/(F.std(0)+1e-5)
        # pezzi da 30 s con 4 s di margine
        W,C=3000,400;out=[];i=0
        while i<len(F):
            a=max(0,i-C);b=min(len(F),i+W+C);y=s.o.run(None,{s.o.get_inputs()[0].name:F[a:b].T[None].astype('f4'),s.o.get_inputs()[1].name:np.array([b-a],'i8')})[0][0]
            k=(i-a)//s.sub;n=(min(len(F),i+W)-i+s.sub-1)//s.sub;out.append(y[k:k+n]);i+=W
        return np.concatenate(out)
    def words(s,w):
        # BPE come nell'app: si unisce sempre la coppia con il numero piu' basso
        p=[c for c in '▁'+w if c in s.tok]
        while len(p)>1:
            c=[(s.tok[p[i]+p[i+1]],i) for i in range(len(p)-1) if p[i]+p[i+1] in s.tok]
            if not c: break
            i=min(c)[1];p[i:i+2]=[p[i]+p[i+1]]
        # "I", "I'm": la rete le scrive maiuscole, in un pezzo solo
        if (w=='i' or w.startswith("i'")) and p[:2]==['▁','i'] and '▁I' in s.tok: p[:2]=['▁I']
        return [s.tok[x] for x in p]
NUM={'0':'zero','1':'one','2':'two','3':'three','4':'four','5':'five','6':'six','7':'seven','8':'eight','9':'nine'}
def norm(l):
    l=re.sub(r'\[[^\]]*\]',' ',l);l=unicodedata.normalize('NFD',l.lower());l=''.join(c for c in l if not unicodedata.combining(c)).replace('’',"'")
    l=re.sub(r'\d',lambda m:' '+NUM[m[0]]+' ',l);return re.findall(r"[a-z']+",l)
def allinea(LP,righe,S,star=-2.2):
    """Viterbi CTC. Tra una riga e l'altra puo' esserci voce non scritta (ad lib): stato libero a costo fisso."""
    tk=[];own=[]
    for r,l in enumerate(righe):
        for w in norm(l):
            t=S.words(w)
            tk+=t;own+=[r]*len(t)
    if not tk: return None
    if S.sub==8:
        LP=LP.copy();A=LP.copy()
        for i in set(tk): LP[:,i]=np.logaddexp.reduce(A[:,S.alt[i]],axis=1)
    T=len(LP);best=LP.max(1);free=np.minimum(best,0)+star*(LP.argmax(1)!=S.blk)*.0+np.where(LP.argmax(1)==S.blk,0,star)
    N=len(tk);tk=np.array(tk);own=np.array(own);first=np.r_[True,own[1:]!=own[:-1]]
    # stati: 2n = vuoto/libero prima del token n, 2n+1 = token n
    K=2*N+1;D=np.full(K,-1e9,'f8');D[0]=0;B=np.zeros((T,K),'i1')
    gap=np.zeros(K,bool);gap[0::2]=True;isf=np.zeros(K,bool);isf[0]=isf[-1]=True;isf[2*np.where(first)[0]]=True
    same=np.r_[False,tk[1:]==tk[:-1]]
    for t in range(T):
        e=np.empty(K);e[1::2]=LP[t,tk];e[0::2]=LP[t,S.blk];e[isf]=np.maximum(e[isf],free[t])
        a=D;b=np.r_[-1e9,D[:-1]];c=np.r_[-1e9,-1e9,D[:-2]].copy();c[0::2]=-1e9;c[1::2][same]=-1e9
        m=np.stack([a,b,c]);k=m.argmax(0);D=m[k,np.arange(K)]+e;B[t]=k
        if t==0: D[2:]=-1e9
    k=K-1 if D[-1]>=D[-2] else K-2;st=np.zeros(T,int)
    for t in range(T-1,-1,-1): st[t]=k;k-=int(B[t,k])
    out=[]
    lp=LP[np.arange(T),np.where(st%2==1,tk[np.minimum(st//2,N-1)],S.blk)]
    for r in range(len(righe)):
        i=np.where(own==r)[0]
        if not len(i): out.append(None);continue
        f=np.where((st>=2*i[0]+1)&(st<=2*i[-1]+1))[0]
        tf=f[st[f]%2==1];out.append((f[0]*S.sec,f[-1]*S.sec+S.sec,float(lp[tf].mean()) if len(tf) else -9))
    return out
