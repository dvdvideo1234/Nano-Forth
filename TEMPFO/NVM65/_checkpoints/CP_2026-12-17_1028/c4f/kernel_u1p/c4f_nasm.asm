bits 16
cpu 8086
org 100h
S_START:
S___40TIB equ 65454
S__40FIB equ 65388
S___40BCK equ 65338
S___40FWD equ 65298
S___40FLS equ 65258
S__40TBUF equ 65000
S___40R_TOP equ 64960
S___40R_BTM equ 64448
S___40S_TOP equ 64432
S___40S_BTM equ 63920
S___40MACTOP equ 63904
S___40MACADR equ 61440
S__40VOCTOP equ 57344
mov BX, 01000h
mov AH, 04Ah
int 021h
mov AX, 3
int 010h
times ((($-$$)+0)&1) nop
S__ABORT equ $+1
mov BP, S___40S_TOP
call S__40DBG_OFF
times ((($-$$)+0)&1) nop
S__QUIT equ $+1
mov SP, S___40R_TOP
call S__40RET
dw S__INIT
S__40MAINLP:
dw S__DLIT, S___40TIB, 80
S___40_ACCEPT:
dw S__NOP, S__NOP
S___40_OK:
dw S__NOP, S__JUMP, S__40MAINLP
times ((($-$$)+0)&1) nop
S__OPER:
dw S__WARY
S___40NUMBER:
dw 0
dw 0
S___40COMPNUM:
dw 0
dw 0, 0, 0
S__MSB:
dw S___CONS, 128
S__FIB:
dw S___CONS, S__40FIB
S__TBUF:
dw S___CONS, S__40TBUF
S__FIRST:
dw S___CONS, S__40VOCTOP
S__0:
dw S___CONS, 0
dw S___SETVAR
S__ETIB:
dw S___CONS, 0
times ((($-$$)+0)&1) nop
S__LTIBX:
dw S__LTIB, S__EX
dw S___SETVAR
S__LTIB:
dw S___CONS, 0
times ((($-$$)+0)&1) nop
S__TX:
dw S__T, S__EX
dw S___SETVAR
S__T:
dw S___CONS, S__40VOCTOP
times ((($-$$)+0)&1) nop
S__HX:
dw S__H, S__EX
dw S___SETVAR
S__H:
dw S___CONS, 0
dw S___SETVAR
S__VT:
dw S___DEFER, S__T
dw S___SETVAR
S__VDBG:
dw S___DEFER, S__NOOP
dw S___SETVAR
S__VPIN:
dw S___DEFER, S__NOOP
dw S___SETPNT
S__INIT:
dw S___DEFER, S__NOOP
dw S___VAR3
dw S___SETPNT
S__FIND:
dw S___DEFER, S__NOOP
times ((($-$$)+0)&1) nop
S__CFND:
dw S__NOP
times ((($-$$)+0)&1) nop
S__FND:
dw S___PAR
call S__40METHOD
repe cmpsb
ret
S__40METHOD:
pop DX
pop DI
pop AX
S__40FND:
db 3,249
db 139,223
lea DI, [DI+4]
mov CL, [DI]
jcxz S_XFND_3F
inc CX
db 139,240
call DX
jnz S__40FND
mov CL, 1
stc
adc [BX+2], CX
xchg BX, AX
S_XFND_3F:
push AX
push CX
S__40PARX1:
jmp S__40PARX
times ((($-$$)+0)&1) nop
dw S__EX
times ((($-$$)+0)&1) nop
S__UPDICT:
dw S__H, S__WSTR
times ((($-$$)+0)&1) nop
S__DPUSH:
dw S__TX
times ((($-$$)+0)&1) nop
S__MPUSH:
dw S___PAR
pop DI
pop CX
pop SI
db 3,241
std
cmpsb
rep movsb
cld
inc DI
S__40MPUSH:
push DI
jmp short S__40PARX1
times ((($-$$)+0)&1) nop
S__DLIT:
dw S__RLDP
times ((($-$$)+0)&1) nop
S__LIT:
dw S__RLDP
times ((($-$$)+0)&1) nop
S__NOOP:
dw S__RET
times ((($-$$)+0)&1) nop
S__C_40 equ $+1
mov BH, [BX]
times ((($-$$)+0)&1) nop
S__HW_B equ $+1
db 50,219
times ((($-$$)+0)&1) nop
S__H_L equ $+1
xchg BL, BH
jmp short S__40NOP3
times ((($-$$)+0)&1) nop
S__LDSTA equ $+1
db 139,250
xchg BX, [DI]
jmp short S__40NOP3
times ((($-$$)+0)&1) nop
S__4P equ $+1
inc BX
inc BX
times ((($-$$)+0)&1) nop
S__2P equ $+1
inc BX
inc BX
jmp short S__40NOP3
times ((($-$$)+0)&1) nop
S__1M equ $+1
db 3Dh
nop
times ((($-$$)+0)&1) nop
S__2M equ $+1
dec BX
dec BX
jmp short S__40NOP3
times ((($-$$)+0)&1) nop
S__TARY equ $+1
shl BX, 1
times ((($-$$)+0)&1) nop
S__5ARY equ $+1
db 3,243
times ((($-$$)+0)&1) nop
S__LARY equ $+1
shl BX, 1
times ((($-$$)+0)&1) nop
S__WARY equ $+1
shl BX, 1
times ((($-$$)+0)&1) nop
S__BARY equ $+1
db 3,222
jmp short S__40RET
times ((($-$$)+0)&1) nop
S___SCANER equ $+1
db 87h,229
push BX
pop DX
pop CX
pop DI
db 87h,229
xchg AX, BX
push CX
call SI
pop BX
je S__40_401__L65
db 139,203
S__40_401__L65:
inc CX
db 43,217
times ((($-$$)+0)&1) nop
S__RET equ $+1
S__40RET:
pop SI
S__40NOP3:
jmp S__40NOP
times ((($-$$)+0)&1) nop
S__TROFFX equ $+1
call S__40DBG_OFF
db 3Ch
times ((($-$$)+0)&1) nop
S__1PX equ $+1
inc BX
db 3Dh
times ((($-$$)+0)&1) nop
S__40CALL_IP equ $+1
call SI
jmp short S__40RET
times ((($-$$)+0)&1) nop
S__RDROPX equ $+1
pop AX
db 3Dh
times ((($-$$)+0)&1) nop
S__PLSX equ $+1
add BX, [SI]
jmp short S__40RET
times ((($-$$)+0)&1) nop
S___SETPNT equ $+1
pop word [SI+2]
db 3Dh
times ((($-$$)+0)&1) nop
S__ANDX equ $+1
and BX, [SI]
jmp short S__40RET
times ((($-$$)+0)&1) nop
S__INT:
dw S___PAR
pop AX
mov byte [S__40INT], AL
pop AX
pop BX
pop CX
pop DX
push DS
push ES
push BP
int 021h
S__40INT equ $-1
pop BP
pop ES
pop DS
push DX
push CX
push BX
push AX
pushf
jmp short S__40PARX
times ((($-$$)+0)&1) nop
S__PARSE:
S___40PARSE:
dw S__NOP, S__ETIB, S__LTIBX
times ((($-$$)+0)&1) nop
S__PARS:
dw S___PAR
pop CX
pop DI
pop AX
db 43,249
cmp AL, ' '
jne S__40_40SKIPX__L80
jcxz S__40_40SKIPX__L80
repe scasb
je S__40_40SKIPX__L80
dec DI
inc CX
S__40_40SKIPX__L80:
db 139,223
jcxz S__40_40WEX__L80
repne scasb
jne S__40_40WEX__L80
dec DI
S__40_40WEX__L80:
db 43,251
push BX
push DI
push CX
S__40PARX:
db 87h,229
pop DX
times ((($-$$)+0)&1) nop
S__DROPX equ $+1
jmp short S__40DROPX
times ((($-$$)+0)&1) nop
S__DEC equ $+1
dec word [BX]
jmp short S__40DROP
times ((($-$$)+0)&1) nop
S__AST equ $+1
db 139,211
times ((($-$$)+0)&1) nop
S__DROP equ $+1
jmp short S__40DROP
times ((($-$$)+0)&1) nop
S__RST equ $+1
db 139,227
jmp short S__40DROP
times ((($-$$)+0)&1) nop
S__DST equ $+1
db 139,235
jmp short S__40DROP
times ((($-$$)+0)&1) nop
S__POPSTX equ $+1
pop SI
db 3Ch
times ((($-$$)+0)&1) nop
S___SETVAR equ $+1
lodsw
mov [SI], BX
db 3Ch
times ((($-$$)+0)&1) nop
S__PUSHX equ $+1
push BX
S__40DROPX:
pop SI
jmp short S__40DROP
times ((($-$$)+0)&1) nop
S__CRSTP equ $+1
pop DI
xchg BX, AX
stosb
push DI
jmp short S__40DROP
times ((($-$$)+0)&1) nop
S__RSTP equ $+1
pop DI
xchg BX, AX
stosw
push DI
jmp short S__40DROP
times ((($-$$)+0)&1) nop
S__CSTR equ $+1
mov AL, [BX]
inc BX
jmp short S__40K0
times ((($-$$)+0)&1) nop
S__NEQ equ $+1
times ((($-$$)+0)&1) nop
S__XOR equ $+1
xor BX, [BP]
jmp short S__40NIP
times ((($-$$)+0)&1) nop
S__BE equ $+1
xchg AX, BX
mov AH, 00Eh
int 010h
db 3Dh
times ((($-$$)+0)&1) nop
S__INC equ $+1
inc word [BX]
jmp short S__40DROP
times ((($-$$)+0)&1) nop
S__FOR equ $+1
mov SI, [SI]
times ((($-$$)+0)&1) nop
S__PUSH equ $+1
push BX
S__40DROP:
mov BX, [BP]
times ((($-$$)+0)&1) nop
S__NIP equ $+1
S__40NIP:
inc BP
inc BP
jmp short S__40NOP
times ((($-$$)+0)&1) nop
S__NAND:
dw S___ADROPX
db 35,216
times ((($-$$)+0)&1) nop
S__NOT equ $+1
inc BX
times ((($-$$)+0)&1) nop
S__NEG equ $+1
neg BX
jmp short S__40NOP
times ((($-$$)+0)&1) nop
S___VAR3 equ $+1
lodsw
lodsw
times ((($-$$)+0)&1) nop
S___VAR equ $+1
xchg AX, SI
db 3Ch
times ((($-$$)+0)&1) nop
S__POPX equ $+1
pop AX
db 3Ch
times ((($-$$)+0)&1) nop
S___CONS equ $+1
lodsw
pop SI
jmp short S__40WPUSH
times ((($-$$)+0)&1) nop
S__WSTR equ $+1
mov AX, [BX]
inc BX
inc BX
jmp short S__40WPUSH
times ((($-$$)+0)&1) nop
S__BK equ $+1
db 51,192
int 016h
db 10,192
je S__40K
S__40K0:
db 50,228
S__40K:
jmp short S__40WPUSH
times ((($-$$)+0)&1) nop
S__PLAVG equ $+1
add BX, [BP]
mov [BP], BX
times ((($-$$)+0)&1) nop
S__2DIV equ $+1
S__402DIV:
rcr BX, 1
jmp short S__40NOP
times ((($-$$)+0)&1) nop
S__CSEG equ $+1
push CS
db 3Ch
times ((($-$$)+0)&1) nop
S__OVER equ $+1
push word [BP]
db 3Ch
times ((($-$$)+0)&1) nop
S__SPLD equ $+1
push BP
db 3Ch
times ((($-$$)+0)&1) nop
S__RPLD equ $+1
push SP
db 3Ch
times ((($-$$)+0)&1) nop
S__DUP equ $+1
push BX
times ((($-$$)+0)&1) nop
S__DZ0 equ $+1
times ((($-$$)+0)&1) nop
S__POP equ $+1
jmp short S__40RPOP
times ((($-$$)+0)&1) nop
S__DZ2 equ $+1
pop AX
inc AX
inc AX
db 3Ch
times ((($-$$)+0)&1) nop
S__DZ1 equ $+1
pop AX
inc AX
inc AX
db 3Dh
times ((($-$$)+0)&1) nop
S__ALD equ $+1
push DX
S__40RPOP:
pop AX
jmp short S__40WPUSH
times ((($-$$)+0)&1) nop
S__RLDP equ $+1
pop DI
mov AX, [DI]
inc DI
S__40WPUSH1:
inc DI
S__40_J:
push DI
times ((($-$$)+0)&1) nop
S__40_ equ $+1
S__40WPUSH:
xchg BX, AX
db 87h,229
push AX
S__40SWPSTK:
db 87h,229
times ((($-$$)+0)&1) nop
S__NOP equ $+1
S__40NOP:
lodsw
S___40_DBG:
test AL, 1
S__40DBG2:
jz S__40NEST
dec AX
jmp AX
times ((($-$$)+0)&1) nop
S__POSTX equ $+1
lodsw
db 3Dh
times ((($-$$)+0)&1) nop
S__EX equ $+1
S__40EX:
pop AX
S__40NEST:
xchg SI, AX
S__40RPUSH:
push AX
jmp short S__40NOP
S___40JDBG:
jmp S__40BPDBG
times ((($-$$)+0)&1) nop
S__IFM equ $+1
jmp short S__40IFM
times ((($-$$)+0)&1) nop
S__NEXT equ $+1
pop AX
dec AX
push AX
db 0B8h+0
times ((($-$$)+0)&1) nop
S__MIF equ $+1
inc BX
S__40IFM:
dec BX
jns S__40JUMP
times ((($-$$)+0)&1) nop
S__SKIP equ $+1
S__40SKIP:
lodsw
jmp short S__40NOP
times ((($-$$)+0)&1) nop
S__SKIP_3F equ $+1
db 11,219
jz S__40IF1
jmp short S__40NOP
times ((($-$$)+0)&1) nop
S__IF equ $+1
inc BX
S__40IF1:
dec BX
db 87h,229
pop BX
db 87h,229
S__40IFZ:
jnz S__40SKIP
times ((($-$$)+0)&1) nop
S___POINT equ $+1
times ((($-$$)+0)&1) nop
S___DEFER equ $+1
times ((($-$$)+0)&1) nop
S__JUMP equ $+1
S__40JUMP:
mov SI, [SI]
jmp short S__40NOP
times ((($-$$)+0)&1) nop
S__RDROP equ $+1
pop AX
db 3Ch
times ((($-$$)+0)&1) nop
S__BP equ $+1
int3
db 3Dh
times ((($-$$)+0)&1) nop
S__LD equ $+1
mov BX, [BX]
jmp short S__40NOP
times ((($-$$)+0)&1) nop
S__XR equ $+1
pop AX
xchg BX, AX
jmp short S__40RPUSH
times ((($-$$)+0)&1) nop
S__XA equ $+1
pop AX
xchg AX, DX
jmp short S__40RPUSH
times ((($-$$)+0)&1) nop
S_POP_40EX:
dw S__POP
times ((($-$$)+0)&1) nop
S___40EXEC:
dw S__LD
times ((($-$$)+0)&1) nop
S__EXEC:
dw S___ADROPX
jmp short S___40_DBG
times ((($-$$)+0)&1) nop
S__ASTR equ $+1
pop DI
mov AX, [DI]
mov AH, 0
db 3,199
or AL, 1
xchg AX, DI
jmp short S__40WPUSH1
times ((($-$$)+0)&1) nop
S__CRLDP equ $+1
pop DI
mov AX, [DI]
mov AH, 0
jmp short S__40WPUSH1
S__40DBG:
ret
times ((($-$$)+0)&1) nop
S__J equ $+1
pop DI
pop AX
push AX
jmp short S__40_J
times ((($-$$)+0)&1) nop
S__ULESS:
dw S___ADROPX
db 43,216
jmp short S__40FLAG
times ((($-$$)+0)&1) nop
S__ZEQX equ $+1
pop SI
times ((($-$$)+0)&1) nop
S__ZEQ equ $+1
neg BX
cmc
db 0B8h+0
times ((($-$$)+0)&1) nop
S__0LESS equ $+1
shl BX, 1
times ((($-$$)+0)&1) nop
S__ZERO equ $+1
S__40FLAG:
db 27,219
jmp short S__40NOP4
times ((($-$$)+0)&1) nop
S__PMUL equ $+1
test byte [BP], 1
jz S__40D2DIV
db 3,218
times ((($-$$)+0)&1) nop
S__D2DIV equ $+1
S__40D2DIV:
rcr BX, 1
rcr word [BP], 1
jmp S__40NOP
times ((($-$$)+0)&1) nop
S__SDIV equ $+1
shl word [BP], 1
rcl BX, 1
db 59,218
jb S__40NOP4
db 43,218
times ((($-$$)+0)&1) nop
S__U1P equ $+1
inc word [BP]
S__40NOP4:
jmp S__40NOP
times ((($-$$)+0)&1) nop
S__MROT equ $+1
xchg BX, [BP+2]
times ((($-$$)+0)&1) nop
S__SWAP equ $+1
xchg BX, [BP]
db 3Dh
times ((($-$$)+0)&1) nop
S__2MUL equ $+1
shl BX, 1
jmp short S__40NOP4
times ((($-$$)+0)&1) nop
S__B_3F:
dw S__PUSH
times ((($-$$)+0)&1) nop
S__BSCN:
dw S__XR, S__CSTR, S__POP
times ((($-$$)+0)&1) nop
S__BSCAN:
dw S___SCANER
repne scasb
ret
times ((($-$$)+0)&1) nop
S__WSCN:
dw S__XR, S__WSTR, S__POP
times ((($-$$)+0)&1) nop
S__WSCAN:
dw S___SCANER
repne scasw
ret
times ((($-$$)+0)&1) nop
S___ADROPX equ $+1
xchg AX, BX
db 87h,229
pop BX
db 87h,229
times ((($-$$)+0)&1) nop
S___ARET equ $+1
pop DI
db 87h,254
jmp DI
times ((($-$$)+0)&1) nop
S___PAR equ $+1
push DX
db 87h,229
push BX
db 51,201
times ((($-$$)+0)&1) nop
S___ASM equ $+1
jmp SI
times ((($-$$)+0)&1) nop
S__WFIND:
dw S__T
times ((($-$$)+0)&1) nop
S__WFND:
dw S___PAR
call S__40METHOD
cmp SI, [DI-4]
ret
S__40DBG_OFF:
db 0B8h+7
test AL, 1
S__40DBG_:
xchg DI, word [S___40_DBG]
ret
times ((($-$$)+0)&1) nop
S__TROFF_3F equ $+1
call S__40DBG_OFF
db 129,255
test AL, 1
jmp S__40IFZ
times ((($-$$)+0)&1) nop
S__TRONM_3F:
dw S__TROFF_3F, S__NOOP
dw S__EX
times ((($-$$)+0)&1) nop
S__TRON:
dw S__40CALL_IP
S__40DBG_ON:
db 0B8h+7
db 00EBh, S___40JDBG-S__40DBG2
jmp short S__40DBG_
S__40BPDBG:
push AX
call S__40DBG_OFF
call S__40EX
dw S__JUMP
S__BPDBG:
dw S__NOP, S__BK, S___ADROPX
cmp AL, 'S'
je S__40DBHE
call S__40DBG_ON
S__40DBHE:
pop AX
test AL, 1
jmp S__40DBG2
times ((($-$$)+0)&1) nop
