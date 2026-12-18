import sys,importlib
d=sys.argv[1]; sys.path.insert(0,d)
import nibforth, run_nvm
x=nibforth.build(open(d+'/kernel.f',encoding='utf-8').read())
import glob
for f in sorted(glob.glob('/home/claude/nvm65/new6502/tests_*.txt'))+['/tmp/extra.txt']:
    o,n,_=run_nvm.run(None,open(f).read(),x=x); print('=====',f); print(o)
