import json,collections
items=json.load(open('dis_npn.json'))
res={}
for a in (0,1000,2000,3000): res.update({int(k):v for k,v in json.load(open('rtn_%d.json'%a)).items()})
idx=0; okI=0; bad=[]
for k,(h,srcs,parts) in enumerate(items):
    got=''.join((res.get(idx+j) or '?') for j in range(len(srcs)))
    if got==h: okI+=1
    else: bad.append((h,srcs,got))
    idx+=len(srcs)
print('инструкции: байт по байт еднакви %d от %d'%(okI,len(items)))
for b in bad[:20]: print(b)
