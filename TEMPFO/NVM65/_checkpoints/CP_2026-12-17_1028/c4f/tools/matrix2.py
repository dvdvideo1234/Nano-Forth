import sys, os, shutil, subprocess, tempfile
from concurrent.futures import ThreadPoolExecutor
SRC='/home/claude/c4fw'
HOSTS={  # име: (.COM, добавя ли .CF, работна папка)
 'PIF2':('pif2/PIF2.COM',False,''),
 'CF0':('ARCH2/CF0.COM',True,''),
 'CF0a':('ARCH/CF0.COM',True,'ARCH'),
 'CFTH03':('CF/CFTH03.COM',False,''),
 'PIFa2':('ARCH2/PIF.COM',False,'ARCH2'),
}
TESTS=sys.argv[1].split(','); hosts=sys.argv[2].split(',') if len(sys.argv)>2 else list(HOSTS)
tag=sys.argv[3] if len(sys.argv)>3 else 'x'
def one(h,t):
    d=tempfile.mkdtemp(prefix='m_',dir='/home/claude/mt'); w=os.path.join(d,'w'); shutil.copytree(SRC,w)
    com,autoext,sub=HOSTS[h]; cwd=os.path.join(w,sub)
    name=t[:-3] if autoext and t.upper().endswith('.CF') else t
    if not os.path.exists(os.path.join(cwd,t)): name='../'+name
    keys=': IT ;\\r: TT ;\\r: PRM ;\\rINCLUDE %s\\r\\r'%name
    r=subprocess.run(['timeout','500','python3','/home/claude/c4f_run/runf.py',os.path.join(w,com),keys,cwd,os.environ.get('MAXI','250000000'),'20000'],capture_output=True,text=True)
    open('/home/claude/c4f_run/log/%s_%s_%s.txt'%(tag,h,t),'w').write(r.stdout+r.stderr)
    shutil.rmtree(d); return h,t
with ThreadPoolExecutor(2) as ex:
    for h,t in ex.map(lambda p: one(*p), [(h,t) for t in TESTS for h in hosts]): print(h,t,flush=True)
