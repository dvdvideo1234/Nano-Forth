; ARM_M1.ASM - bytes 0100-05DB of ARM_R.COM (module without source)
; Restored by disassembly; round-trip checked against the bytes
; (530 items, 0 differences).
; Names come from references in arm_dom/arm_funs/ARM_M2; L_xxxx are generic labels.
; Not recoverable from the bytes: comments, original names of L_xxxx labels,
; the layout names of the variables (var_xxxx) and of the list-header fields.
;
; External addresses used by this module (defined in other modules):
;   init_arm     28E3h  (ARM_MAIN, target of the first jmp)
;   intro        2573h  (arm_unit)
;   with_names   1E4Eh  (arm_funs)
;   bad_write    20A2h  (arm_funs)
;   del_dom_list 09C1h, dom_09A1 09A1h, dom_09BA 09BAh, dom_0987 0987h  (arm_dom)
;
; The "nop" at 035Eh is TASM single-pass padding present in the bytes
; (kept explicitly so the bytes match).
; "db 0B1h" at 01F0h and 042Dh is the "mov cl,#" trick (skips the next stc).

start:   jmp     init_arm      ; ARM_MAIN code at 28E3h
         db      'VERSION 8.00 FOI-COMERCE ARCHIVE MANAGER'
L_012B:
     mov bx,[si+2]
     jmp short item_release
semafor      dw      1
error_ptr    dw      60h           ; errors_addr
var_0134     dw      0
pid          dw      0
var_0138     dw      0
var_013A     dw      0
temp         dw      0,0,0
names_ptr    dd      0
var_0146     dw      17h
domain_bufs  dw      0
a_flags      dd      0
close_file:
     push si
     push bx
     cmp si,1A8h
     mov si,bx
     jne L_015B
     call L_046D
L_015B:
     mov cx,offset L_017F
     call L_059A
     mov cx,[si-0Ah]
     or cl,1
     inc cx
     jcxz L_0171
     call dos_f1
     dw      3E00h,lr1
L_0171:
     pop bx
     pop si
item_release:
     call item_delete
     mov cx,bx
     xchg [si+4],cx
     mov [bx-8],cx
     ret
L_017F:
     call item_srch
     jae item_release
     ret
pre_chk:
     mov ax,afiles_list+4
     or ax,ufiles_list+4
     jne L_0193
     call L_01B3
     jb L_019C
L_0193:
     ret
close_sys:
     xor ax,ax
close_sysz:
     call L_01B0
     call L_01C7
L_019C:
     call L_01D1
L_019F:
     call L_01F4
L_01A2:
     call item_push
af_search:
     call item_srch_i
afiles_list:
     dw      0,0,0,L_05C2
L_01B0:
     call L_01C7
L_01B3:
     call L_01D1
L_01B6:
     call L_01F4
uf_push:
     call item_push
uf_search:
     call item_srch_i
ufiles_list:
     dw      0,0,0,L_051B
L_01C7:
     pop si
     add si,0Ch
L_01CB:
     call L_01D5
     jae L_01CB
     ret
L_01D1:
     pop si
     add si,9
L_01D5:
     push ax
     mov cx,[si+2]
L_01D9:
     jcxz L_01F1
     mov bx,cx
     cmp ax,[bx-2]
     je L_01E7
     cmp ax,[bx-4]
     jne L_01EC
L_01E7:
     mov cx,[bx-6]
     jmp short L_01D9
L_01EC:
     call close_file
     clc
     db      0B1h            ;mov cl,#
L_01F1:
     stc
     pop ax
     ret
L_01F4:
     pop si
     add si,6
     call item_delete
     mov cx,bx
     xchg [si+4],cx
     mov [bx-8],cx
     les ax,[bx-4]
     mov dx,es
     mov di,[bx-0Ah]
     ret
L_020C:
     push ax
     push dx
     push di
     push si
     call word ptr [si+6]
     pop si
     pop di
     pop dx
     pop ax
     jmp short item_ins
item_push:
     pop si
     add si,3
item_pushz:
     mov cx,[si+4]
     jcxz L_020C
item_ins:
     mov bx,[si+4]
     mov cx,[bx-8]
     mov [si+4],cx
L_022B:
     mov [bx-0Ah],di
     mov [bx-4],ax
     mov [bx-2],dx
L_0234:
     mov cx,[si]
     jcxz L_0248
     mov di,cx
     mov cx,bx
     xchg [di-6],cx
     mov [bx-6],cx
     mov [bx-8],di
     jcxz L_0251
     ret
L_0248:
     mov [bx-8],cx
     mov [bx-6],cx
     mov [si+2],bx
L_0251:
     mov [si],bx
     ret
dos_f0:
     mov dh,[di-4]
     mov cx,[di-3]
     mov dl,0
     shl dx,1
     rcl cx,1
dos_f1:
     mov bx,[si-0Ah]
     shr bx,1
dos_f:
     test byte ptr cs:pid+1,0FFh
     jne L_027E
     push bx
     mov ah,62h
     int 21h
     mov cs:pid,bx
     mov bx,cs
     mov ah,50h
     int 21h
     pop bx
L_027E:
     pop ax
     add ax,4
     push ax
     push bp
     xchg bp,ax
     mov ax,cs:[bp-4]
     and ah,7Fh
     int 21h
     jb L_0298
     call word ptr cs:[bp-2]
L_0294:
     pop bp
     jb L_02B4
L_0297:
     ret
L_0298:
     test byte ptr cs:[bp-3],80h
     stc
     je L_0294
     pop bp
     jmp short L_0297
L_02A3:
     xchg di,bx
     call dword ptr [bx+si]
     jae L_0297
     mov cx,[si-0Ah]
     rcr cx,1
     stc
     rcl cx,1
     inc cx
     jne L_0297
L_02B4:
     push cs
     pop ds
     inc al
     je L_02CE
     dec al
     je L_0301
     mov ah,59h
     int 21h
     mov cl,4
     shl ch,cl
     or bl,ch
set_err1:
     mov ah,1
     jmp short set_err
stk_full:
     mov ah,2
L_02CE:
     xchg al,ah
set_err2:
     mov ah,2
set_err:
     mov di,error_ptr
     mov [di-2],bx
     mov [di-4],ax
L_02DC:
     stc
     ret
L_02DE:
     mov ah,3Fh
     lea dx,[di]
     mov cx,200h
     int 21h
     jb lr1
     cmp ax,cx
     jne L_0303
     ret
L_02EE:
     mov ah,40h
     lea dx,[di]
     mov cx,200h
     int 21h
     jb lr1
     cmp ax,cx
     je lr1
     mov al,0FFh
     mov ah,0Eh
L_0301:
     stc
lr1:
     ret
L_0303:
     sub cx,di
     add di,dx
L_0307:
     mov ax,ds
     mov es,ax
     xor ax,ax
     shr cx,1
     rep stosw
     rcl cx,1
     rep stosb
     ret
item_srch_i:
     pop si
item_srch:
     mov cx,[si]
     jmp short L_031E
L_031B:
     mov cx,[bx-8]
L_031E:
     jcxz L_02DC
     mov bx,cx
     cmp ax,[bx-4]
     jne L_031B
     cmp dx,[bx-2]
     jne L_031B
L_032C:
     mov cx,[bx-6]
     jcxz L_0351
     mov cx,offset L_0234
     push cx
item_delete:
     les cx,[bx-8]
     jcxz L_0341
     mov di,cx
     mov [di-6],es
     jmp short L_0344
L_0341:
     mov [si+2],es
L_0344:
     mov di,es
     or di,di
     je L_034F
     mov [di-8],cx
     jmp short L_0351
L_034F:
     mov [si],cx
L_0351:
     ret
get_block:
     call L_0385
     jb L_035F
L_0357:
     call L_04C9
     jb L_0384
     jmp short save_buf
     nop            ;pad
L_035F:
     mov cx,[si-0Ah]
     inc cx
     jcxz L_0384
     mov cx,0FFFh
     and cx,[si+12h]
     jne L_0372
     call L_0372
     jb L_0384
L_0372:
     les ax,[si+12h]
     mov dx,es
     call L_0357
     jb L_0384
     inc word ptr [si+12h]
     jne L_0384
     inc word ptr [si+14h]
L_0384:
     ret
L_0385:
     les ax,[si+0Ch]
     mov dx,es
L_038A:
     mov bx,12h
     call dom_09A1
     jbe L_03B2
     mov bx,0Ch
     call dom_09BA
     call L_0492
     jb L_03B2
     mov cx,200h
     mov di,ds
     mov es,di
     lea di,[bx]
     repe scasb
     jne L_03B4
     add ax,1000h
     jae L_038A
     inc dx
     jmp short L_038A
L_03B2:
     stc
     ret
L_03B4:
     dec di
     mov ax,di
     sub ax,bx
     mov cx,0FFh
L_03BC:
     shl ch,1
     inc cx
     test [di],ch
     je L_03BC
     shl ax,1
     shl ax,1
     shl ax,1
     or al,cl
     xor [di],ch
     or ax,[bx-4]
save_buf:
     mov cx,var_013A
     jcxz L_03EC
     mov bx,cx
L_03D8:
     push bx
     push ax
     push dx
     push di
     mov di,8
     call L_02A3
     pop di
     pop dx
     pop ax
     pop bx
     jb L_03EC
     mov byte ptr [bx-9],0
L_03EC:
     ret
L_03ED:
     test byte ptr [bx-9],1
     je L_03EC
     jmp short L_03D8
L_03F5:
     call dos_f0
     dw      4200h,L_02EE
     retf
L_03FD:
     call dos_f0
     dw      4200h,L_02DE
     retf
L_0405:
     push si
     mov si,offset afiles_list
     mov di,si
     mov cx,[di+2]
     jmp short L_0413
L_0410:
     mov cx,[di-6]
L_0413:
     jcxz L_042E
     mov di,cx
     mov cx,[di+2]
     jcxz L_0410
     push di
     push cx
     mov bx,di
     call L_032C
     pop bx
     pop si
     call L_03ED
     jb L_045E
     call L_047E
     db      0B1h            ;mov cl,#
L_042E:
     stc
     pop si
     jae get_buffer
     mov al,0Ah
     jmp set_err2
get_buffer:
     mov cx,var_0138
     jcxz L_0405
     mov bx,cx
     mov cx,[bx-8]
     mov var_0138,cx
     xor di,di
     call L_022B
     mov var_013A,bx
L_044F:
     xor cx,cx
     mov es,cx
     les cx,es:46Ch
     mov [si+16h],cx
     mov [si+18h],es
L_045E:
     ret
L_045F:
     mov cx,[si]
L_0461:
     jcxz L_045E
     mov bx,cx
     call L_03ED
     mov cx,[bx-8]
     jmp short L_0461
L_046D:
     call del_dom_list
flush_file:
     call L_045F
L_0473:
     mov cx,[si]
     jcxz L_045E
     mov bx,cx
     call L_047E
     jmp short L_0473
L_047E:
     call item_delete
push_buf:
     mov cx,bx
     xchg var_0138,cx
     mov [bx-8],cx
     ret
block1:
     xor ax,ax
     push ax
     inc ax
     pop es
block_es:
     mov dx,es
L_0492:
     mov cx,7Fh
     and dx,cx
     call item_srch
     jae L_04B6
     call get_buffer
     jb L_04B3
     push bx
     push ax
     push dx
     mov di,4
     call L_02A3
     pop dx
     pop ax
     pop bx
     jb L_04B0
     ret
L_04B0:
     call L_047E
L_04B3:
     xor bx,bx
     stc
L_04B6:
     mov var_013A,bx
     ret
L_04BB:
     cmp bx,200h
     jne L_0492
     call item_srch
     jb L_04C9
     call L_047E
L_04C9:
     call get_buffer
     jb L_04B3
     push ax
     lea di,[bx]
     mov cx,200h
     call L_0307
     pop ax
L_04D8:
     mov cx,var_013A
     jcxz L_04E4
     mov di,cx
     mov byte ptr [di-9],1
L_04E4:
     ret
find_opt:
     les di,[bp+0Ch]
     jmp short L_04ED
find_ipt:
     les di,[bp+10h]
L_04ED:
     les ax,es:[di]
find_file_es:
     mov dx,es
     call af_search
     jb L_04FF
     mov si,bx
L_04F9:
     ret
L_04FA:
     mov al,7
     jmp set_err2
L_04FF:
     call uf_search
     jae L_0520
     or ax,ax
     je L_04FA
     or dx,dx
     je L_04FA
     push cx
     push cx
     push dx
     push ax
     push cx
     push ax
     mov ax,3
     push cs
     call intro
     jb L_04F9
L_051B:
     mov si,offset ufiles_list
     mov bx,[si]
L_0520:
     call L_01B6
     call L_01A2
     mov si,bx
     mov di,si
     mov cx,20h
     call L_0307
     mov cx,[si-0Ah]
     or cl,1
     inc cx
     jne L_0562
     call L_0597
     jb get_file_key
     mov di,1Ah
     xchg di,bx
     mov ax,di
     call L_05BA
     mov bx,4
     call L_05AD
     mov bx,8
     call L_05AD
     mov es,cx
     les dx,es:[di+0Ch]
     mov [si+12h],dx
     mov [si+14h],es
     jmp short L_057D
L_0562:
     mov word ptr [si+8],offset L_03F5
     mov [si+0Ah],cs
     mov word ptr [si+4],offset L_03FD
     mov [si+6],cs
L_0572:
     xor cx,cx
     xor dx,dx
     call dos_f1
     dw      4202h,dom_0987
L_057D:
     test byte ptr [si-0Ah],1
     je L_058B
     mov [si+0Ah],cs
     mov word ptr [si+8],offset bad_write
L_058B:
     call L_044F
get_file_key:
     mov bx,0FFFCh
L_0591:
     mov dx,[bx+si+2]
     mov ax,[bx+si]
     ret
L_0597:
     mov cx,offset item_srch
L_059A:
     mov bx,offset with_names
     push bx
     jmp short get_file_key
L_05A0:
     mov si,di
     call L_046D
     mov bx,si
     call L_019F
     jmp uf_push
L_05AD:
     mov es,cx
     les ax,es:[bx+di]
     mov dx,es
     or dx,dx
     jne L_05BC
     add ax,di
L_05BA:
     mov dx,cx
L_05BC:
     mov [bx+si],ax
     mov [bx+si+2],dx
     ret
L_05C2:
     mov bx,16h
     mov si,[si]
     jmp short L_05D5
L_05C9:
     mov cx,[si-8]
     jcxz L_05A0
     mov si,cx
     call dom_09A1
     jae L_05C9
L_05D5:
     mov di,si
     call L_0591
     jmp short L_05C9
