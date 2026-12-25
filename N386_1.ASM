;======================================================================
; n86_386_opt.asm  -- Nano-Forth VM (COM, 80386 optimized)
;======================================================================

.386
.model tiny
.code
org 100h
use16

;----------------------------------------------------------------------
; Регистри
;----------------------------------------------------------------------
; SP = data stack
; BP = return stack
; SI = IP
; DI = AREG

AREG equ di

;----------------------------------------------------------------------
; Макроси
;----------------------------------------------------------------------

X   MACRO
  xchg sp,bp
ENDM

RPUSH MACRO reg
  X
  push reg
  X
ENDM

RPOP MACRO reg
  X
  pop reg
  X
ENDM

;----------------------------------------------------------------------
start:
    jmp nano_init

;----------------------------------------------------------------------
; INNER
;----------------------------------------------------------------------

nano:
    pop si

main:
    lodsw
    test al,1
    jz nest

    ; --- nibble packed ---
    dec ax
    mov nibtmp,ax

    mov cx,3
    mov nibi,cx

    ; extract all nibbles (386 fast shifts)
    mov ax,nibtmp
    mov bl,al
    and bl,0Fh
    mov nib0,bl

    mov bl,ah
    and bl,0Fh
    mov nib2,bl

    mov ax,nibtmp
    shr ax,4
    mov bl,al
    and bl,0Fh
    mov nib1,bl

    mov bl,ah
    and bl,0Fh
    mov nib3,bl

dispatch:
    mov bx,nibi
    mov bl,nib0[bx]
    shl bx,1
    jmp word ptr table[bx]

;----------------------------------------------------------------------
nest:
    xchg ax,si
    RPUSH ax
    jmp main

;----------------------------------------------------------------------
; TABLE
;----------------------------------------------------------------------

table:
    dw N_JMP
    dw N_P2DIV
    dw N_XOR
    dw N_NAND
    dw N_IF
    dw N_J
    dw N_DUP
    dw N_POP
    dw N_IFM
    dw N_RSTORE
    dw N_PUSH
    dw N_RFETCH
    dw N_RET
    dw N_XR
    dw N_XA
    dw N_ESC

;----------------------------------------------------------------------
; DATA
;----------------------------------------------------------------------

nibtmp dw 0
nibi   dw 0
nib0   db 0
nib1   db 0
nib2   db 0
nib3   db 0

;======================================================================
; PRIMITIVES
;======================================================================

N_ESC:
    jmp si

;----------------------------------------------------------------------
N_IFM:
    pop ax
    dec ax
    push ax
    js main
    jmp main

;----------------------------------------------------------------------
N_JMP:
    mov cx,nibi
    jcxz main

    mov ax,nibtmp
    dec cx
    xor cl,3

    shl ax,cl
    sar ax,cl

    add si,ax
    jmp main

;----------------------------------------------------------------------
N_IF:
    pop cx
    jcxz N_JMP
    jmp main

;----------------------------------------------------------------------
N_RET:
    RPOP si
    jmp main

;----------------------------------------------------------------------
N_P2DIV:
    pop cx
    pop ax
    add ax,cx

    mov cx,ax
    rcr ax,1

    push cx
    push ax
    jmp nibdone

;----------------------------------------------------------------------
N_NAND:
    pop ax
    pop cx
    and ax,cx
    not ax
    push ax
    jmp nibdone

;----------------------------------------------------------------------
N_XOR:
    pop ax
    pop cx
    xor ax,cx
    push ax
    jmp nibdone

;----------------------------------------------------------------------
N_PUSH:
    pop ax
    RPUSH ax
    jmp nibdone

;----------------------------------------------------------------------
N_POP:
    RPOP ax
    push ax
    jmp nibdone

;----------------------------------------------------------------------
N_DUP:
    pop ax
    push ax
    push ax
    jmp nibdone

;----------------------------------------------------------------------
N_J:
    push word ptr [bp+2]
    jmp nibdone

;----------------------------------------------------------------------
N_RFETCH:
    xchg si,[bp]
    lodsw
    xchg si,[bp]
    push ax
    jmp nibdone

;----------------------------------------------------------------------
N_RSTORE:
    pop ax
    xchg AREG,[bp]
    stosw
    jmp nibdone

;----------------------------------------------------------------------
N_XA:
    xchg AREG,[bp]
    jmp nibdone

;----------------------------------------------------------------------
N_XR:
    pop ax
    xchg ax,[bp]
    push ax
    jmp nibdone

;----------------------------------------------------------------------
nibdone:
    dec nibi
    jns dispatch
    jmp main

;======================================================================
; INIT
;======================================================================

nano_init:
    cld
    xor AREG,AREG
    mov sp,0FFFEh
    mov bp,0EFFEh

    call nano

    ; test thread
    dw 6C01h

end start