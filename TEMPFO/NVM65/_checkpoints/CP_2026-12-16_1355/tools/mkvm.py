t=open('/tmp/sk2.asm',encoding='utf-8',errors='replace').read().replace('\r\n','\n')
i=t.index('  align 2\n;=====')
t=t[:i].rstrip('\n')+'\n'
def R(a,b,cnt=1):
    global t
    assert t.count(a)==cnt,(a,t.count(a)); t=t.replace(a,b)
R('  lda   pcy ','  lda   pc_y'); R('  sty   pcy ','  sty   pc_y')
R("""decz:
    lda  0,x
    bne  inr2         ;decr 0,x
    dec  1,x
inr2:
    dec  0,x""","""decz:
    lda  0,x
    bne  dz1          ;decr 0,x
    dec  1,x
dz1:
    dec  0,x""")
R("""fl_yes:
  lda  dst_hi
  ldy  dst_lo
  ldx  #0
  sec
  ret""","""fl_yes:               ; намерено (h се взема от dst в to_res)
  ldx  #0
  sec
  rts""")
R("  jsr fl_lp\n  ldx #2\n  rts","  jsr fl_lp\n  ldx #1              ; флаг = X*2+C: 3 намерено / 2 не е\n  rts")
R("""to_res:
  bcs  fl_res""","""to_res:
  bcc  fl_noz
  lda  dst_hi         ; намерено: h = dst (A и Y може да са развалени)
  ldy  dst_lo
  bcs  fl_res         ; винаги""")
p=open('/tmp/tprim.py',encoding='utf-8').read()
k0=p.index('    t=t[:i]+"""cp_diff:'); cmp_new=p[k0+len('    t=t[:i]+"""'):p.index('"""+t[j:]',k0)]
i=t.index('cp_diff:'); j=t.index('x_pars:'); t=t[:i]+cmp_new+t[j:]
k=p.index('    t=t[:i]+"""x_pars:'); pars_new=p[k+len('    t=t[:i]+"""'):p.index('"""+t[j:]',k)]
i=t.index('x_pars:'); j=t.index(';x_find:'); t=t[:i]+pars_new+t[j:]
R(""";   A register after: FIND -> after the name / terminating 0, CMOVE -> dst+n,
;   CMOVE> -> dst, CMP -> 0 (equal) or address in a2 of the first difference,
;   PARS -> the first unread byte""",""";   results on the stack: CMOVE ( src dst n -- dst+n ), CMOVE> ( src dst_end n -- dst' ) (PUSHMEM),
;   CMP ( a1 a2 n -- 0 | address in a2 of the first difference ), FIND ( s t r -- h f | s 0 )
;   A register after: FIND -> after the name / terminating 0, PARS -> the first unread byte""")
R("""x_cmove:                  ; CMOVE  ( src dst n -- )  ascending, A = dst+n""","""x_cmove:                  ; CMOVE  ( src dst n -- dst+n )  ascending""")
R("""x_cmovu:                  ; CMOVE>  ( src dst n -- )  descending, A = dst""","""x_cmovu:                  ; CMOVE>  ( src dst_end n -- dst' )  descending; dst' = dst_end-n (PUSHMEM)""")
R("""x_cmp:                    ; CMP  ( a1 a2 n -- 0 / diff)  A = a2 if not equal, - the address first difference""","""x_cmp:                    ; CMP  ( a1 a2 n -- 0 | a )  a = the address in a2 of the first difference""")
R(""";x_find:     ; FIND ( s t r -- a 1 | s 0 ) s - target; t - top of dictionary; r - regim""",""";x_find:     ; FIND ( s t r -- h f | s 0 ) s - target; t - top of dictionary; r - regim
            ; r.hi: 0 = no skip; 1..254 = skip k entries; $FF = compile search: "name`" then "name",
            ;       f = 1 / 3 / 2 (the newest entry is skipped: the name being defined is not visible)
            ; r.lo: 0 = by name (s = [len][chars]); 1..2 = s itself is the key (xt);
            ;       3..4 = s + one more cell from the stack (xt + MTD); >= 5 = s points to the key;
            ;       bit 7 = only entries with SSSSS = n""")
open('/home/claude/nvm65/new6502/N65FORTH.src','w',encoding='utf-8').write(t)
