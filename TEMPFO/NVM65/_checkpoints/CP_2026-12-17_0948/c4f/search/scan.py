import libarchive, os, hashlib, json, io, sys
roots=['/mnt/user-data/uploads/c4f/ARCH','/mnt/user-data/uploads/CrystalForth','/mnt/user-data/uploads/Nano-Forth']
arcs=[]
for r in roots:
    for dp,dn,fn in os.walk(r):
        for f in fn:
            if f.lower().endswith(('.rar','.zip')): arcs.append(os.path.join(dp,f))
idx=[]
def scan(name,data,depth=0):
    try:
        with libarchive.memory_reader(data) as a:
            for e in a:
                if not e.isfile: continue
                b=b''.join(e.get_blocks())
                p=e.pathname
                idx.append({'arc':name,'path':p,'size':len(b),'md5':hashlib.md5(b).hexdigest()})
                if p.upper().endswith(('.COM','.C1','.CF','.CNM','.EXE','.BAT')) or 'NF_FILES' in p.upper():
                    os.makedirs('ex',exist_ok=True)
                    fn='ex/'+hashlib.md5(b).hexdigest()+'_'+os.path.basename(p.replace('\\','/'))
                    open(fn,'wb').write(b)
                if p.lower().endswith(('.rar','.zip')) and depth<3: scan(name+'!'+p,b,depth+1)
    except Exception as ex: idx.append({'arc':name,'error':str(ex)})
for a in arcs: scan(a.replace('/mnt/user-data/uploads/',''),open(a,'rb').read())
json.dump(idx,open('idx.json','w'),indent=0)
print(len(arcs),'архива',len(idx),'записа', 'грешки:',[x for x in idx if 'error' in x][:5])
