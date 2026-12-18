import sys; sys.path.insert(0,'/home/claude/c4f_run')
from dosrun import run
com, keys, cwd = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3]
mx = int(sys.argv[4]) if len(sys.argv)>4 else 200_000_000
import os
o,d = run(com, keys, cwd, args=os.environ.get('DOSARGS',''), maxins=mx)
o=o.replace('\r\n','\n').replace('\r','\n')
print(o[-int(sys.argv[5]) if len(sys.argv)>5 else -6000:])
print('--- изход:', d.exitcode, 'чака:', d.waiting, 'блокове:', d.blocks, 'неподдържани:', d.unimpl[:8])
if len(o.strip())<20: print('--- ЕКРАН ---'); print(d.screen())
