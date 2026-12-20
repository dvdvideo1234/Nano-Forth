# -*- coding: cp1251 -*-
# мини-компилатор: общото подмножество на Forth -> нишки за 65TOKEN_NEW (as65)
import re
MAP={'DUP':'P_DUP+1','DROP':'P_DROP+1','SWAP':'P_SWAP+1','OVER':'P_OVER+1','ROT':'N_ROT','>R':'P_PUSH+1','R>':'P_POP+1',
 'R@':'P_I+1','@':'N_FETCH','!':'N_STORE','C@':'N_C_','C!':'W_CSTORE','+':'N_ADD','-':'N_SUB','1+':'P_INC+1','1-':'P_DEC+1',
 '=':'N_EQU','<':'N_LESS','0=':'P_ZEQ+1','AND':'N_AND','OR':'W_OR','NIP':'P_NIP+1','2DUP':'W_2DUP','2*':'N_2MUL','EXIT':'P_RET+1'}
INL={'2DROP':['P_DROP+1','P_DROP+1']}
PRE='''    align 2
W_CSTORE:
  dw  P_PUSH+1, P_CRSTOREP+1, P_RDROPX+1
W_OR:
  dw  P_NOT+1, P_SWAP+1, P_NOT+1, P_NAND+1, P_RET+1
W_2DUP:
  dw  P_OVER+1, P_OVER+1, P_RET+1
'''
def lab(n): return 'W_'+''.join(c if c.isalnum() else '_%02X'%ord(c) for c in n)
def compile(src):
    src=re.sub(r'\\.*','',src); toks=src.split(); out=[PRE]; i=0; cells=[]; ctl=[]; k=[0]; cur=None
    def new(): k[0]+=1; return 'L%d'%k[0]
    def emit(x): cells.append(x)
    def flush():
        for c in cells:
            if c.endswith(':'): out.append(c)
            else: out.append('  dw  '+c)
        cells.clear()
    while i<len(toks):
        t=toks[i].upper(); i+=1
        if t==':': cur=toks[i].upper(); i+=1; flush(); emit(lab(cur)+':'); continue
        if t==';': emit('P_RET+1'); flush(); continue
        if t=='RECURSE': emit(lab(cur)); continue
        if t=='IF': l=new(); emit('P_IF+1'); emit(l); ctl.append(l); continue
        if t=='ELSE': l=new(); emit('P_JMP+1'); emit(l); emit(ctl.pop()+':'); ctl.append(l); continue
        if t=='THEN': emit(ctl.pop()+':'); continue
        if t=='BEGIN': l=new(); emit(l+':'); ctl.append(l); continue
        if t=='UNTIL': emit('P_IF+1'); emit(ctl.pop()); continue
        if t=='WHILE': l=new(); emit('P_IF+1'); emit(l); b=ctl.pop(); ctl.append(l); ctl.append(b); continue
        if t=='REPEAT': b=ctl.pop(); emit('P_JMP+1'); emit(b); emit(ctl.pop()+':'); continue
        if t in MAP: emit(MAP[t]); continue
        if t in INL: [emit(x) for x in INL[t]]; continue
        if re.fullmatch(r'-?\$?[0-9A-F]+',t) and (t.lstrip('-').startswith('$') or t.lstrip('-').isdigit()):
            v=int(t.replace('$','0x'),0) if '$' in t else int(t); emit('N_LIT'); emit('$%04X'%(v&0xFFFF)); continue
        emit(lab(t))
    flush(); return '\n'.join(out)+'\n'
