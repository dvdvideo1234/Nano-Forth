exec(open('/tmp/xdbg.py').read())
L1=lambda s: s.encode('utf-8').decode('latin1')
vms=''.join('$%X VMSYM %s\n'%(v,k.upper()) for k,v in sorted(sym.items()))
XF=L1(open(D+'XCOMP.F',encoding='utf-8').read())
def xc(srcs, cmds):
    o,n,m,h=run('LOAD XCOMP.F\nLOAD VMSYMS.F\n'+cmds,{'XCOMP.F':XF,'VMSYMS.F':vms,'KT.F':L1(srcs)})
    return o,n,m,h
