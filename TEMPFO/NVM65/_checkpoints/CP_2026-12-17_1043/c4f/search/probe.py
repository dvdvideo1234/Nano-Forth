import glob,hashlib,os,subprocess,tempfile,shutil,json,re
from concurrent.futures import ThreadPoolExecutor
c={}
for p in glob.glob('/mnt/user-data/uploads/**/*.COM',recursive=True)+glob.glob('/home/claude/c4fw/**/*.COM',recursive=True)+glob.glob('/home/claude/arcx/ex/*.COM'):
    b=open(p,'rb').read()
    if len(b)<8000 or len(b)>65280: continue
    m=hashlib.md5(b).hexdigest(); c.setdefault(m,[]).append(p)
idx=json.load(open('idx.json'))
src={x['md5']:x['arc']+'!'+x['path'] for x in idx}
def run(m):
    p=c[m][0]; d=tempfile.mkdtemp(dir='/tmp'); shutil.copy(p,d+'/H.COM')
    r=subprocess.run(['timeout','120','python3','/home/claude/c4f_run/runf.py',d+'/H.COM',"' DEA> H.\\r' T' H.\\r' INCLUDE H.\\r",d,'15000000','700'],capture_output=True,text=True)
    shutil.rmtree(d); return m,r.stdout
res={}
with ThreadPoolExecutor(2) as ex:
    for m,o in ex.map(run,list(c)): res[m]=o
json.dump({'c':c,'res':res,'src':src},open('probe.json','w'))
