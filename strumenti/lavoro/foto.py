import re,base64,sys,io
from PIL import Image
t=re.sub(r'(?m)^\S+Z ','',open(sys.argv[1],errors='replace').read()); I=[]
for n,b in re.findall(r'FOTO_INIZIO (\w+)\n(.*?)\n?FOTO_FINE',t,re.S):
  b=re.sub(r'[^A-Za-z0-9+/]','',b); b+='='*(-len(b)%4)
  try: x=Image.open(io.BytesIO(base64.b64decode(b))); x.load(); I.append(x); print(n,x.size)
  except Exception as e: print(n,e)
w,h=I[0].size; o=Image.new('RGB',((w+10)*len(I),h))
for k,x in enumerate(I): o.paste(x,((w+10)*k,0))
o.save(sys.argv[2]); print([l for l in t.splitlines() if 'crash' in l or '.ips' in l][-3:])
