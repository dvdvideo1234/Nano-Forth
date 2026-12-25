; ARM_M2.ASM - bytes 0A1A-1B85 of ARM_R.COM (module without source)
; Restored by disassembly; round-trip checked against the bytes.
; Names come from references in other modules; L_xxxx are generic labels.
; Comments and the original names of L_xxxx labels are not recoverable.
;
; T_1021 (7 words) and T_0DBE (4 words) are jump/dispatch tables.
; "call selectz/L_15BB/L_15C3/L_15CB" and "call dos_f1" are followed by 2 inline words.
; "db 0B8h/0B1h/0BEh/0B9h" are the skip-next-instruction tricks (mov r,#).
; Every "nop" is TASM single-pass padding present in the bytes (kept so bytes match).

indexel_move:
     push bp
     mov bp,sp
     mov cx,0A8h
     push cs
     push cx
     les ax,[bp+0Ch]
     mov dx,es
     les di,[bp+4]
     call L_0F94
     jb L_0A47
     les ax,[bp+8]
     mov dx,es
     les di,[bp+4]
     call L_0F92
     jb L_0A47
     les ax,[bp+0Ch]
     mov dx,es
     les di,[bp+4]
     call L_0F8D
L_0A47:
     mov sp,bp
     pop bp
     ret 0Ch
L_0A4D:
     mov dx,es
L_0A4F:
     push di
     call L_0492
     pop di
     jb L_0A62
     mov ax,[bx+di]
     mov dl,[bx+di+2]
     mov cx,dx
     and dl,7Fh
     or cl,cl
L_0A62:
     ret
L_0A63:
     call L_0A4F
     jb L_0A62
     jne L_0A62
L_0A6A:
     les ax,[bx-4]
     mov dx,es
     push bp
     mov bp,sp
     push dx
     push ax
     push di
     call get_block
     jb L_0A9B
     push dx
     push ax
     les ax,[bp-4]
     call block_es
     jb L_0A9B
     pop ax
     pop cx
     pop di
     mov [bx+di],ax
     mov dx,cx
     or cl,80h
     mov [bx+di+2],cl
     call save_buf
     jb L_0A9B
     mov cx,80h
     or cl,dl
L_0A9B:
     mov sp,bp
     pop bp
     ret
make_index?_es:
     mov dx,es
make_index?:
     push bp
     mov bp,sp
     push cx
     mov cx,offset L_0AF7
     push cx
     call L_0A4F
     jb L_0AF7
     je L_0AE6
     jns L_0AE1
     les di,[bp+4]
     mov bx,es
L_0AB7:
     push bx
     push di
     call L_0492
     pop di
     pop es
L_0ABE:
     jb L_0AE0
     push si
     or dl,80h
     mov si,14h
     nop            ;pad
     call dom_09AA
     pop si
     jne L_0AE1
     and dl,7Fh
L_0AD1:
     mov cx,4Ah
     nop            ;pad
     xchg bx,ax
     push dx
     call rcv_memz
     xchg bx,ax
     sub di,dx
     sub bx,dx
     pop dx
L_0AE0:
     ret
L_0AE1:
     mov al,4
     jmp set_err2
L_0AE6:
     test byte ptr [bp-1],80h
     je L_0AF6
     call L_0A6A
     jb L_0AF6
     call L_0492
     jae L_0AFD
L_0AF6:
     stc
L_0AF7:
     mov sp,bp
     pop bp
     ret 4
L_0AFD:
     mov di,bx
     mov bl,[bp-2]
     xor bh,bh
     dec bl
     mov [bp-1],bl
     jns L_0B0D
     xor bl,bl
L_0B0D:
     inc bx
     push dx
     push ax
     xor dx,dx
     mov ax,200h
     call dom_098E
     mov [di+10h],bl
     nop            ;pad
     mov [di+0Eh],ax
     nop            ;pad
     test byte ptr [bp-1],80h
     jne L_0B3D
     mov ax,54h
     call dom_098E
     jcxz L_0B2F
     inc ax
L_0B2F:
     mov [di+0Ch],ax
     nop            ;pad
     dec word ptr [di+8]
     nop            ;pad
     dec word ptr [di+0Ah]
     nop            ;pad
     jmp short L_0B4B
L_0B3D:
     mov word ptr [di+8],40h
     nop            ;pad
     dec word ptr [di+4]
     nop            ;pad
     dec word ptr [di+6]
     nop            ;pad
L_0B4B:
     pop ax
     pop dx
     or dl,80h
     mov [di],ax
     nop            ;pad
     nop            ;pad
     mov [di+2],dx
     nop            ;pad
     mov [di+14h],ax
     nop            ;pad
     mov [di+16h],dx
     nop            ;pad
     mov byte ptr [di+13h],2
     nop            ;pad
     and dl,7Fh
     call save_buf
     jb L_0AF7
     les di,[bp+4]
     jmp L_0AD1
L_0B73:
     mov cx,703h
     and ch,bl
     shr bx,cl
     mov cl,1
     xchg cl,ch
     shl ch,cl
L_0B80:
     ret
del_index:
     call L_0492
     jb L_0B80
     or ax,dx
     je L_0B80
     mov al,5
     xor ch,ch
     mov cl,[bx+13h]
     nop            ;pad
     shr cx,1
     dec cx
     mul cl
     xchg di,ax
     les ax,[bx+di+14h]
     nop            ;pad
     mov dx,es
L_0B9E:
     jcxz L_0BC5
     push bp
     mov bp,sp
     push dx
     push ax
     dec cx
     push cx
     mov di,1FBh
L_0BAA:
     push di
     les ax,[bp-4]
     call L_0A4D
     je L_0BBB
     jb L_0BBB
     mov cx,[bp-6]
     call L_0B9E
L_0BBB:
     pop di
     sub di,3
     jns L_0BAA
     pop cx
     pop ax
     pop dx
     pop bp
L_0BC5:
     mov cx,0FFFh
     and cx,ax
     xor ax,cx
     push cx
     call L_0492
     lea di,[bx]
     pop cx
     jb L_0B80
     call dom_099E
     jbe L_0BDD
     call dom_09BA
L_0BDD:
     mov bx,cx
     call L_0B73
     or [bx+di],ch
     jmp L_04D8
L_0BE7:
     xor cx,cx
L_0BE9:
     or dx,dx
     jne L_0BF1
     mul bx
     jmp short L_0BFC
L_0BF1:
     push cx
     xchg cx,ax
     xchg dx,ax
     mul bx
     xchg cx,ax
     mul bx
     add dx,cx
     pop cx
L_0BFC:
     add ax,cx
     adc dx,0
     ret
L_0C02:
     call L_10AC
     jae L_0C08
     ret
L_0C08:
     mov al,es:[di+10h]
     cbw
     mov di,cx
     sub di,ax
     xchg cx,ax
     lea di,[bx+di+3]
     les ax,[bp+4]
     cmp word ptr [bp-6],offset L_0A4F
     jne L_0C23
     xchg di,ax
     jmp rcv_memz
L_0C23:
     push es
     push ds
     pop es
     pop ds
     call rcv_memz
     jmp save_buf
L_0C2D:
     sub di,ax
     js L_0C39
     dec cx
L_0C32:
     cmp [bx+di],dh
     je L_0C2D
     jmp L_0CED
L_0C39:
     mov di,[bp-16h]
     les bx,[bp-10h]
L_0C3F:
     inc di
     inc di
     cmp di,[bp-12h]
     jae L_0C55
     add bx,5
     mov cx,[bp+di-24h]
     jcxz L_0C3F
     dec cx
     mov [bp-10h],bx
     jmp L_0D2B
L_0C55:
     cmp byte ptr [bp-8],4
     je L_0C5D
L_0C5B:
     stc
     ret
L_0C5D:
     mov cx,1
     mov [bp-16h],di
     inc di
     inc di
     mov [bp-12h],di
     jmp short L_0C8F
     nop            ;pad
L_0C6B:
     sub di,ax
     js L_0C39
     dec cx
L_0C70:
     cmp [bx+di],dh
     je L_0C8F
     cmp dl,dh
     je L_0C6B
     jmp short L_0CED
L_0C7A:
     add di,ax
     cmp di,200h
     jae L_0CAD
     inc cx
L_0C83:
     cmp [bx+di],dh
     je L_0C8F
     cmp dl,dh
     je L_0C7A
     jmp short L_0CED
L_0C8D:
     jne L_0C5B
L_0C8F:
     mov di,[bp-16h]
L_0C92:
     mov [bp+di-24h],cx
     dec di
     dec di
     js L_0CAA
     mov cx,[bp-14h]
     jne L_0C92
     jcxz L_0CA8
     les bx,[bp-4]
     mov cx,es:[bx+0Eh]
     dec cx
L_0CA8:
     jmp short L_0C92
L_0CAA:
     jmp L_0D6B
L_0CAD:
     les di,[bp-4]
     mov al,es:[di+13h]
     mov di,[bp-16h]
     mov bx,[bp-10h]
L_0CBA:
     inc di
     inc di
     cmp di,ax
     jae L_0C55
     add bx,5
     cmp di,[bp-12h]
     jb L_0CD0
     add byte ptr [bp-12h],2
     xor cx,cx
     jmp short L_0CD3
L_0CD0:
     mov cx,[bp+di-24h]
L_0CD3:
     inc cx
     cmp cx,0AAh
     jae L_0CBA
     mov [bp-10h],bx
     jmp short L_0D2B
     nop            ;pad
L_0CE0:
     add di,ax
     cmp di,200h
     jae L_0CAD
     inc cx
L_0CE9:
     cmp [bx+di],dh
     je L_0CE0
L_0CED:
     mov dl,[bx+di]
     mov ax,[bx+di-2]
     mov di,[bp-16h]
     mov [bp+di-24h],cx
     dec di
     dec di
     js L_0D6B
     cmp dl,80h
     jae L_0D04
     jmp L_10EC
L_0D04:
     les bx,[bp-10h]
     mov es:[bx],cl
     sub bx,5
     mov [bp-10h],bx
     mov es:[bx+1],ax
     mov es:[bx+3],dx
     mov cx,[bp-14h]
     or di,di
     jne L_0D2B
     jcxz L_0D2B
     push di
     mov di,[bp-4]
     mov cx,es:[di+0Eh]
     dec cx
     pop di
L_0D2B:
     mov [bp+di-24h],cx
     mov [bp-16h],di
L_0D31:
     les ax,es:[bx+1]
     mov dx,es
     mov cx,dx
     or cx,ax
     jne L_0D44
     test byte ptr [bp-8],2
     jmp L_0C8D
L_0D44:
     call L_0492
     jb L_0D98
L_0D49:
     mov di,[bp-16h]
     mov cx,[bp+di-24h]
     mov ax,3
     or di,di
     jne L_0D5D
     les di,[bp-4]
     mov al,es:[di+10h]
L_0D5D:
     push ax
     mul cx
     xchg di,ax
     pop ax
     add di,ax
     dec di
     mov dx,[bp-16h]
     jmp word ptr [bp-6]
L_0D6B:
     mov di,[bp-12h]
     xor ax,ax
     xor dx,dx
     mov bx,0AAh
     jmp short L_0D7C
L_0D77:
     call L_0BE9
     jb L_0D98
L_0D7C:
     dec di
     dec di
     mov cx,[bp+di-24h]
     jne L_0D77
     les di,[bp-4]
     mov bx,es:[di+0Eh]
     call L_0BE9
     jb L_0D98
     sub ax,es:[di+0Ch]
     sbb dx,0
     jae L_0DA4
L_0D98:
     les di,[bp-4]
     stc
L_0D9C:
     mov ch,0C0h
     jmp short L_0DB9
L_0DA0:
     mov sp,bp
     pop bp
     ret
L_0DA4:
     mov cx,[bp-16h]
     jcxz L_0DAB
     jmp short L_0D9C
L_0DAB:
     mov cx,[bp-24h]
L_0DAE:
     mov es:[di+8],ax
     mov es:[di+0Ah],dx
L_0DB6:
     or ch,[bp-12h]
L_0DB9:
     mov es:[di+11h],cx
     ret
T_0DBE:
     dw      L_0C70,L_0C32,L_0C83,L_0CE9
L_0DC6:
     cmp dx,[bp-0Ah]
     jne L_0DCE
     cmp ax,[bp-0Ch]
L_0DCE:
     ret
L_0DCF:
     cmp byte ptr [bp-8],4
     jae L_0DDB
     call L_0DC6
     cmc
     jmp short L_0DDE
L_0DDB:
     call L_0DC6
L_0DDE:
     jae L_0DCE
     mov dx,[bp-0Ah]
     mov ax,[bp-0Ch]
L_0DE6:
     ret
L_0DE7:
     jb L_0DE6
     call L_0DCF
     mov ch,80h
     jmp short L_0DB6
L_0DF0:
     mov cl,0A9h
     db      0B8h            ;mov ax,#
L_0DF3:
     mov cl,0
     mov ch,0
     mov [bp-14h],cx
     mov cl,0
     mov bx,[bp-8]
     mov ax,cs:[bx+T_0DBE]
     mov [bp-6],ax
     mov ax,cx
     jae L_0E0F
     mov al,es:[di+12h]
L_0E0F:
     test bl,2
     jne L_0E18
     mov bx,offset L_0DE7
     push bx
L_0E18:
     mov cl,0Eh
     and al,cl
     mov di,ax
     mov [bp-16h],di
     call L_100D
     les bx,[bp-10h]
     jmp L_0D31
L_0E2A:
     call L_0E8D
     ja L_0E45
     call L_10AC
     jae L_0E37
     jns L_0DF3
     ret
L_0E37:
     jne L_0DF3
     jmp short L_0E45
L_0E3B:
     call L_10AC
     jae L_0E43
     jns L_0DF3
     ret
L_0E43:
     je L_0DF3
L_0E45:
     les ax,[bp-0Ch]
     mov dx,es
L_0E4A:
     ret
L_0E4B:
     call L_0E8D
     ja L_0E45
     call L_10AC
     jae L_0E58
     jns L_0DF0
     ret
L_0E58:
     je L_0E45
L_0E5A:
     jmp short L_0DF0
L_0E5C:
     call L_0E8D
     jbe L_0E81
     cbw
     mov [bp-12h],ax
     dec ax
     dec ax
     mov es:[di+12h],al
     mov cx,es:[di+0Eh]
     xchg di,ax
     je L_0E75
     mov cx,0AAh
L_0E75:
     dec cx
     mov [bp+di-24h],cx
     mov [bp-16h],di
     xchg di,ax
     stc
     jmp L_0DF0
L_0E81:
     call L_10AC
     jae L_0E89
     jns L_0E5A
     ret
L_0E89:
     je L_0E5A
     jmp short L_0E45
L_0E8D:
     les di,[bp-4]
     mov al,es:[di+13h]
     cmp [bp-12h],al
     ret
L_0E98:
     call L_10AC
     jb L_0E4A
     je L_0E4A
     mov di,offset L_0F13
     push di
     xor di,di
     mov [bp-16h],di
     mov [bp-14h],di
     mov word ptr [bp-6],offset L_0EC2
L_0EB0:
     jne L_0EBA
     call L_0F09
     jb L_0EBA
     jmp L_0D49
L_0EBA:
     mov cx,[bp-14h]
     jcxz L_0E4A
     jmp L_045F
L_0EC2:
     sub di,ax
     lea di,[bx+di+1]
     xchg cx,ax
     call L_0307
     call save_buf
     jb L_0EBA
     mov cx,[bp-16h]
     jcxz L_0EE9
     les di,[bp-10h]
     les ax,es:[di-4]
     mov dx,es
     call L_0BC5
     mov cx,[bp-16h]
     jb L_0EBA
     inc word ptr [bp-14h]
L_0EE9:
     inc cx
     inc cx
     cmp cx,[bp-12h]
     jae L_0EBA
     mov [bp-16h],cx
     call L_0F09
     jb L_0EBA
     add word ptr [bp-10h],5
     xor ax,ax
     mov di,bx
     mov cx,100h
     push ds
     pop es
     repe scasw
     jmp short L_0EB0
L_0F09:
     les di,[bp-10h]
     les ax,es:[di+1]
     jmp block_es
L_0F13:
     les di,[bp-4]
     mov bx,es
     les ax,es:[di]
     mov dx,es
     jmp L_0AB7
L_0F20:
     mov bx,[bp-14h]
     nop            ;pad
     mov si,[bp-12h]
     nop            ;pad
     mov cx,ss
     lea di,[bp-6Eh]
     les ax,[bp-8]
     nop            ;pad
     and ax,0FE00h
tree_path_es:
     mov dx,es
     mov es,cx
     mov cx,es:[di+11h]
     or cx,cx
     je L_0F7A
     js L_0F78
     cmp dx,es:[di+0Ah]
     jne L_0F78
     cmp ax,es:[di+8]
     jne L_0F78
L_0F4E:
     and cx,1FFh
     inc cx
     mov al,es:[di+10h]
     cmp al,2
     jb L_0F63
     je L_0F61
     mul cl
     xchg cx,ax
     db      0B8h            ;mov ax,#
L_0F61:
     shl cx,1
L_0F63:
     sub cx,3
     push es
     push di
     les ax,es:[di+14h]
     mov di,cx
     call L_0A4D
     mov cx,di
     pop di
     pop es
     jb L_0FF4
     ret
L_0F78:
     xor cx,cx
L_0F7A:
     shl bx,1
     mov bx,4
L_0F7F:
     jae L_0FB6
     mov cx,offset L_0A63
     jmp short L_0FB9
deldomel:
     call release_dom
delement:
     mov cx,ds
     mov es,cx
L_0F8D:
     mov bx,5
     jmp short L_0FB6
L_0F92:
     stc
     db      0B1h            ;mov cl,#
L_0F94:
     clc
     mov bx,6
     jmp short L_0F7F
tree_func:
     mov es,cx
     cmp bx,4
     jae not_el
     test bl,2
     jne L_0FB6
     cmp dx,0FFFFh
     jb L_0FB6
     mov cx,es:[di+0Ch]
     not cx
     cmp ax,cx
     jb L_0FB6
     xchg cx,ax
L_0FB6:
     mov cx,offset L_0A4F
L_0FB9:
     push bp
     mov bp,sp
     push es
     push di
     push cx
     shl bx,1
     push bx
     push dx
     push ax
     push es
     lea sp,[bp-24h]
     mov cx,offset L_0DA0
     push cx
     add ax,es:[di+0Ch]
     adc dx,0
     jb not_el
     push word ptr cs:[bx+T_1021]
     mov bx,es:[di+0Eh]
     xor di,di
     call dom_098E
     mov bx,0AAh
     jmp short L_0FFD
not_el:
     xor cx,cx
     cmc
     dec cx
not_el?:
     jae L_0FF3
     mov dx,0FFFFh
     mov ax,dx
L_0FF3:
     ret
L_0FF4:
     mov cx,0C000h
     jmp L_10FD
L_0FFA:
     call dom_098E
L_0FFD:
     mov [bp+di-24h],cx
     inc di
     inc di
     mov cx,ax
     or cx,dx
     jne L_0FFA
     mov [bp-12h],di
     dec di
     dec di
L_100D:
     mov ax,di
     shl ax,1
     shl ax,1
     add ax,di
     shr ax,1
     add ax,13h
     add ax,[bp-4]
     mov [bp-10h],ax
     ret
T_1021:
     dw      L_0E4B,L_0E5C,L_0E2A,L_0E3B,L_10AC,L_0E98,L_0C02
L_102F:
     add di,14h
L_1032:
     add di,5
     les bx,[bp-4]
     mov ax,es:[bx]
     mov dx,es:[bx+2]
     call word ptr [bp-6]
     jb L_1068
     je L_1068
     jns L_1065
     push di
     les di,[bx+di-5]
     push es
     push di
     xor di,di
     call L_0A4F
     pop ax
     pop dx
     pop di
     jb L_1068
     or cx,[bx]
     je L_106B
     cmp ax,[bx]
     jne L_1065
     cmp dl,[bx+2]
     je L_1077
L_1065:
     jmp L_10EC
L_1068:
     jmp L_10EF
L_106B:
     mov [bx],ax
     mov [bx+2],dl
     push di
     call save_buf
     pop di
     jb L_1068
L_1077:
     mov bx,[bp-4]
     lea cx,[bx+di-1]
     cmp cx,[bp-10h]
     jb L_1032
     call L_0F13
     jb L_1068
     mov cl,[bp-12h]
     mov [bx+13h],cl
     call save_buf
     jb L_1068
     call L_0F13
     jb L_1068
     xor cx,cx
L_1099:
     les bx,[bp-10h]
     mov dx,7Fh
     mov ax,es:[bx+1]
     and dx,es:[bx+3]
     mov bx,dx
     or bx,ax
     ret
L_10AC:
     les di,[bp-4]
     mov cx,8Eh
     and cl,es:[di+12h]
     js L_10BF
     jcxz L_10C6
     cmp [bp-12h],cx
     jae L_10C6
L_10BF:
     call L_0F13
     jb L_10EF
     xor cx,cx
L_10C6:
     call L_1099
     jne L_10DE
     mov di,[bp-4]
     mov al,5
     mul byte ptr es:[di+13h]
     shr ax,1
     sub al,5
     xchg di,ax
     call L_102F
     jb L_1105
L_10DE:
     mov di,[bp-12h]
     les bx,[bp-10h]
     cmp cl,[bp-12h]
     jne L_1133
     jmp short L_1145
     nop            ;pad
L_10EC:
     call L_0AE1
L_10EF:
     mov di,[bp-12h]
L_10F2:
     mov cx,di
     mov ch,80h
     les di,[bp-4]
     jae L_10FD
     rcr ch,1
L_10FD:
     or ch,cl
     mov es:[di+11h],cx
     shl ch,1
L_1105:
     ret
L_1106:
     mov ax,es:[bx+1]
     mov dx,es:[bx+3]
L_110E:
     mov es:[bx],cl
     mov [bp-10h],bx
     push di
     mov di,cx
     shl di,1
     add di,cx
     call word ptr [bp-6]
     pop di
     jb L_10F2
     je L_10F2
     jns L_10EC
     les bx,[bp-10h]
     sub bx,5
     mov es:[bx+1],ax
     mov es:[bx+3],dx
L_1133:
     dec di
     dec di
     mov cx,[bp+di-24h]
     jne L_110E
     jmp short L_114C
     nop            ;pad
L_113D:
     cmp es:[bx],cl
     jne L_1106
     sub bx,5
L_1145:
     dec di
     dec di
     mov cx,[bp+di-24h]
     jne L_113D
L_114C:
     mov [bp-10h],bx
     mov di,[bp-4]
     mov ax,[bp-0Ch]
     mov dx,[bp-0Ah]
     call L_0DAE
     jmp L_0F4E
L_115E:
     push word ptr temp+4
     push ss
     mov temp+4,bp
     lea sp,[bp-16h]
     mov [bp-0Ah],sp
     jmp word ptr [bp-4]
L_1170:
     mov dx,400h
L_1173:
     mov cx,1Ch
     mov si,offset L_1269
     pop bx
     push dx
     add cx,dx
     push cx
     push ss
     mov di,sp
     sub di,cx
     db      0B8h            ;mov ax,#
     pop bx
L_1185:
     push es
     push di
     mov ax,sp
     sub ax,cx
     jb L_11A3
     cmp ax,100h
     jb L_11A3
     xchg sp,ax
     les di,[bp-0Ah]
     stosw
     mov [bp-0Ah],di
     xchg bp,ax
     push bx
     push ax
     call si
     pop bp
L_11A0:
     jb L_11A8
     ret
L_11A3:
     call stk_full
     jb L_11A8
L_11A8:
     xor ax,ax
     xor dx,dx
     jmp L_16B9
L_11AF:
     mov al,0
     mov ah,2
     mov ch,1
L_11B5:
     mov cl,ah
     call L_1214
     xchg bp,bx
     mov [bp-2],di
     xchg bp,bx
     xchg bp,di
     mov [bp-4],bx
     xchg bp,di
     jb L_1223
     xchg cx,ax
L_11CB:
     or ah,80h
     jmp short L_11B5
L_11D0:
     pop si
     call L_1214
     xchg bp,bx
     pop word ptr [bp+4]
     pop word ptr [bp+6]
     xchg bp,bx
     push si
L_11DF:
     pop word ptr [bp-4]
     mov bp,di
     jmp word ptr [bp-0Eh]
L_11E7:
     db      0BEh            ;mov si,#
L_11E8:
     xor si,si
     mov ah,2
     pop word ptr [bp-4]
     call L_11CB
     mov bp,bx
     or si,si
     jne L_11FE
     pop word ptr [bp+4]
     pop word ptr [bp+6]
L_11FE:
     jmp word ptr [bp-0Eh]
L_1201:
     mov ax,2
     pop word ptr [bp-4]
     call L_1214
     xor cx,cx
     push cx
     push cx
     push cx
     mov bp,bx
     jmp word ptr [bp-0Eh]
L_1214:
     xor bx,bx
     shl ax,1
     xchg ah,bl
     xchg di,ax
     mov di,[bp+di-16h]
     xchg di,bx
     mov di,[bp+di-16h]
L_1223:
     ret
L_1224:
     mov dx,es:[di+2]
     mov ax,es:[di]
file_chkz:
     or ax,ax
     je L_1232
     cmp dx,1
L_1232:
     ret
L_1233:
     pop cx
     mov [bp-0Eh],cx
     ret
L_1238:
     les di,[bp+0]
     mov [bp-8],di
     mov [bp-6],es
     ret
L_1242:
     pop word ptr [bp-0Eh]
     push ax
     push di
     push cx
     mov bp,[bp-2]
     jmp word ptr [bp-0Eh]
L_124E:
     mov cx,[bp-8]
     not cx
     mov bx,[bp+6]
     dec bx
     and cx,bx
     inc cx
L_125A:
     pop word ptr [bp-0Eh]
     push cx
     mov bp,[bp-4]
     jmp word ptr [bp-0Eh]
L_1264:
     mov cx,[bp+6]
     jmp short L_125A
L_1269:
     call L_1233
     pop ax
     mov cx,[bp+6]
     xor dx,dx
     div cx
     xchg cx,ax
     or dx,dx
     je L_127A
     xchg dx,ax
L_127A:
     mov [bp+4],ax
     push ax
L_127E:
     xor cx,cx
     mov [bp-8],cx
     mov [bp-6],cx
L_1286:
     pop cx
     mov ax,[bp+6]
     cmp cx,ax
     jbe L_128F
     xchg cx,ax
L_128F:
     mov [bp-0Ch],cx
L_1292:
     mov cx,[bp-6]
     sub cx,[bp-8]
     cmp cx,[bp-0Ch]
     jb L_12C0
     je L_12A2
     mov cx,[bp-0Ch]
L_12A2:
     les di,[bp+0]
     add di,[bp-8]
     add [bp-8],cx
     mov ax,es
     call L_1242
     mov di,[bp-8]
     cmp di,[bp-6]
     mov cx,[bp+6]
     mov [bp+4],cx
     je L_127E
     jmp short L_1286
L_12C0:
     mov cx,[bp+4]
     sub cx,[bp-8]
     cmp cx,[bp-0Ch]
     jae L_12E5
     les di,[bp+0]
     mov si,[bp-8]
     mov cx,[bp-6]
     sub cx,si
     add si,di
     push es
     pop ds
     call rcv_memz2
     mov [bp-6],dx
     xor dx,dx
     mov [bp-8],dx
L_12E5:
     mov cx,[bp+4]
     sub cx,[bp-6]
     call L_125A
     pop cx
     jcxz L_1300
     push cx
     les di,[bp+0]
     add di,[bp-6]
     call L_1721
     add [bp-6],dx
     jmp short L_1292
L_1300:
     pop cx
     pop cx
     les di,[bp+0]
     add di,[bp-8]
     mov cx,[bp-6]
     sub cx,[bp-8]
     mov ax,es
     call L_1242
     pop cx
     xor cx,cx
     call L_1242
     pop cx
     jmp L_127E
L_131D:
     and di,0Fh
     xchg [bp-8],di
     shr di,1
     shr di,1
     shr di,1
     shr di,1
     add [bp-6],di
L_132E:
     les di,[bp-8]
     or di,di
     js L_131D
     ret
L_1336:
     mov si,offset L_1600
L_1339:
     mov cx,14h
L_133C:
     les di,[bp+10h]
     pop bx
     push dx
     push ax
     jmp L_1185
L_1345:
     jcxz L_1336
L_1347:
     mov si,offset L_134F
L_134A:
     mov cx,6Eh
     jmp short L_133C
L_134F:
     call L_15C3
     dw      L_1737,L_14F5
L_1356:
     call L_15C3
     dw      L_1737,L_1737
L_135D:
     call L_15BB
     dw      L_17E4,L_17E4
L_1364:
     call L_15BB
     dw      L_17E4,L_14C6
write_file:
     call chk0
     call L_115E
     call L_1336
     call L_16D5
L_1377:
     mov ax,100h
     call L_11CB
     call L_11DF
     jmp short L_13AE
wrblk:
     call L_115E
     mov di,0Ch
     call L_197A
     call L_1336
     mov si,offset L_135D
     call L_16D8
     jmp short L_1377
copy_file:
     call chk0
     call L_115E
     call L_1347
     call L_16D5
     call L_1170
     call L_11AF
     call L_11DF
     call L_1201
L_13AE:
     mov di,[bp-14h]
     mov cx,ss:[di-1Ch]
     or cx,cx
     jne L_13E6
     push bp
     mov bp,di
     mov si,[bp-12h]
     mov cx,[si-0Ah]
     or cl,1
     inc cx
     je L_13E2
     call fseq_len
     mov cx,0FE00h
     and cx,ax
     xchg cx,ax
     call L_18C1
     jb L_13E2
     xchg cx,ax
     call cmp2z
     jae L_13DF
     xchg bx,ax
     mov dx,di
L_13DF:
     call L_192D
L_13E2:
     pop bp
     call L_11A0
L_13E6:
     jmp L_16B4
setlen:
     call L_115E
     les ax,[bp+8]
     mov dx,es
     mov si,offset L_1940
     mov bx,offset L_1443
     push bx
     jmp L_134A
L_13FB:
     mov di,0Ch
     les bx,[bp+0Ch]
     call push_dsc_s
     sub sp,18h
     mov si,offset L_14B8
     call L_16D8
     mov dx,8Ch
     call L_1173
     call L_11AF
     call L_11DF
     call L_1201
     mov ax,[bp+8]
     mov bp,[bp-14h]
L_1422:
     mov si,[bp-12h]
     push ax
     les ax,[bp-22h]
     call block_es
     pop dx
     jb L_1445
     xor di,di
     sub di,[bp-1Ch]
     add bx,[bp-1Eh]
     lea di,[bx+di+3]
     mov [bx+2],dl
     xor ax,ax
     xchg dx,ax
     call save_buf
L_1443:
     jae L_144A
L_1445:
     xor ax,ax
     xor dx,dx
     cmc
L_144A:
     mov bp,temp+4
     jmp L_16B9
L_1451:
     push bx
     les bx,[bp+4]
     call L_18C4
     jae L_144A
     xchg bx,ax
     mov dx,di
     pop bx
     ret
L_145F:
     mov si,[bp-12h]
     les ax,[bp-7]
     mov dx,es
     xor dh,dh
     shr dl,1
     rcr ax,1
     ret
L_146E:
     call L_145F
     jmp short L_147D
L_1473:
     call L_0F20
     jb L_14A3
     les ax,[bp-5Ah]
     mov dx,es
L_147D:
     pop word ptr [bp-0Eh]
     pop bx
     push bx
     call L_04BB
     jb L_14A3
     mov di,1FFh
     and di,[bp-8]
     lea di,[bx+di]
     mov cx,ds
     mov es,cx
     call L_1721
     mov cx,[bp-1Ch]
     jcxz L_14A6
L_149B:
     call save_buf
     jb L_14A3
L_14A0:
     jmp word ptr [bp-0Eh]
L_14A3:
     jmp L_165D
L_14A6:
     cmp [bp-14h],cx
     jne L_149B
     sub di,bx
     cmp di,200h
     je L_149B
     call L_04D8
     jmp short L_14A0
L_14B8:
     call L_15BB
     dw      L_14BF,L_14BF
L_14BF:
     call L_1804
     jb L_151F
     jmp short L_14FF
L_14C6:
     call L_1804
     jb L_151F
     js L_14D2
     call L_17E9
     jmp short L_14FF
L_14D2:
     call L_17E9
     jb L_151F
     mov word ptr [bp-0Ah],offset L_1473
     jmp short L_14E8
L_14DE:
     call L_173C
     jb L_151F
L_14E3:
     mov word ptr [bp-0Ah],offset L_1669
L_14E8:
     call L_1AA0
     jb L_151F
     mov ax,[bp-1Ah]
     mov dx,[bp-18h]
     jmp short L_1519
L_14F5:
     call L_1804
     jb L_151F
     js L_14DE
     call L_173C
L_14FF:
     jb L_151F
L_1501:
     xor di,di
     sub di,[bp-1Ch]
     mov bx,[bp-1Eh]
     lea bx,[bx+di+3]
     les ax,[bp-23h]
     mov dx,es
     mov al,bl
     shr bh,1
     rcl ah,1
     rcl dx,1
L_1519:
     add [bp-8],ax
     adc [bp-6],dx
L_151F:
     ret
L_1520:
     shl cx,1
     mov [bp+18h],cx
     mov [bp-8],di
     mov [bp-6],di
     jmp short L_1501
L_152D:
     jmp L_17DF
L_1530:
     call L_1804
     jb L_151F
     mov di,cx
     mov cl,[bx+di+2]
     mov [bp-24h],cx
     mov [bp+1Ch],ax
     mov [bp+1Eh],dx
     call L_1867
     xchg bx,ax
     cmp di,cx
     jae L_152D
     or di,di
     jne L_155A
     cmp ax,[bp-1Ch]
     jb L_1520
     cmp byte ptr [bp-1Ch],7
     jb L_152D
L_155A:
     mov [bp+18h],cx
     mov word ptr [bp-0Ah],offset L_1473
     mov cx,8000h
     call L_1AA2
     jb L_151F
     les di,[bp-66h]
     mov [bp-8],di
     mov [bp-6],es
     mov cx,[bp+1Ah]
     jcxz L_15AD
     mov cx,[bp+8]
     or cx,cx
     jne L_15AD
     test byte ptr [bp-24h],80h
     je L_15AD
     mov bx,[bp-16h]
     les ax,[bx+8]
     mov dx,es
     les bx,[bp-6Ah]
     call L_18C4
     jne L_15AD
     les ax,[bp-1Ah]
     mov dx,es
     add ax,[bp+1Ch]
     adc dx,[bp+1Eh]
     call L_18C1
     jne L_15AD
     xor cx,cx
     mov [bp+0Ah],cx
     mov [bp+1Ah],cx
L_15AD:
     mov bx,[bp-16h]
     les bx,[bx+8]
     mov [bp-6Ah],bx
     mov [bp-68h],es
     clc
L_15BA:
     ret
L_15BB:
     mov bx,offset L_146E
     mov cx,offset L_1703
     jmp short L_15C9
L_15C3:
     mov bx,offset L_1664
     mov cx,offset L_160B
L_15C9:
     xor ax,ax
L_15CB:
     mov [bp-14h],ax
     mov [bp-0Ah],bx
     mov [bp-0Eh],cx
     les di,[bp+0]
     call L_04ED
     mov [bp-12h],si
selectz:
     pop di
     jb L_15BA
     xor bx,bx
     or ax,ax
     je L_15EA
     or dx,dx
     je L_15ED
L_15EA:
     inc bx
     shl bx,1
L_15ED:
     jmp word ptr cs:[bx+di]
L_15F0:
     mov ax,8007h
     mov bx,offset L_146E
     mov cx,offset L_1703
     call L_15CB
     dw      L_185E,L_1530
L_1600:
     call L_1238
     mov word ptr [bp-0Ah],offset L_163E
L_1608:
     call L_1233
L_160B:
     mov cx,[bp+4]
     jcxz L_162E
L_1610:
     pop word ptr [bp-0Ch]
     call word ptr [bp-0Ah]
     call L_1242
     mov cx,[bp-0Ch]
     add [bp-8],cx
     jae L_1624
     inc word ptr [bp-6]
L_1624:
     sub [bp+4],cx
     jae L_160B
     dec word ptr [bp+6]
     jmp short L_160B
L_162E:
     or cx,[bp+6]
     jne L_1610
     call L_1638
     jmp short L_1610
L_1638:
     pop word ptr [bp-0Eh]
     jmp short L_165C
     nop            ;pad
L_163E:
     call L_132E
     mov ax,es
L_1643:
     mov dx,[bp-0Ch]
     mov cx,[bp+6]
     jcxz L_164E
L_164B:
     xchg dx,cx
     ret
L_164E:
     mov cx,[bp+4]
     cmp cx,dx
     ja L_164B
     mov [bp-0Ch],cx
     ret
L_1659:
     jb L_165D
     ret
L_165C:
     clc
L_165D:
     mov bp,temp+4
     jmp word ptr [bp-4]
L_1664:
     call L_145F
     jmp short L_1673
L_1669:
     call L_0F20
     jb L_165D
     les ax,[bp-5Ah]
     mov dx,es
L_1673:
     mov cx,1FFh
     and cx,[bp-8]
     mov bx,200h
     sub bx,cx
     cmp bx,[bp-0Ch]
     jae L_1686
     mov [bp-0Ch],bx
L_1686:
     push cx
     call L_0492
     pop di
     jb L_165D
     lea di,[bx+di]
     mov ax,ds
     jmp short L_1643
lmove:
     call chk0
     call L_115E
     call L_1336
     jmp short L_16A8
     nop            ;pad
read_file:
     call chk0
     call L_115E
     call L_1347
L_16A8:
     call L_16E3
     mov ax,100h
     call L_11CB
     call L_11DF
L_16B4:
     les ax,[bp+8]
     mov dx,es
L_16B9:
     mov di,[bp-6]
     mov temp+4,di
     lea sp,[bp-2]
     ret
rdblk:
     call L_115E
     mov di,10h
     call L_197A
     mov si,offset L_1356
     call L_134A
     jmp short L_16A8
L_16D5:
     mov si,offset L_1364
L_16D8:
     mov cx,6Eh
     mov dx,200h
     mov ax,offset L_124E
     jmp short L_16EF
L_16E3:
     mov si,offset L_16F8
     mov cx,14h
     mov dx,7FF0h
     mov ax,offset L_1264
L_16EF:
     pop bx
     push dx
     push ax
     les di,[bp+0Ch]
     jmp L_1185
L_16F8:
     call L_1238
     mov word ptr [bp-0Ah],offset L_171E
L_1700:
     call L_1233
L_1703:
     call word ptr [bp+4]
     pop cx
     jcxz L_1717
     push cx
     call word ptr [bp-0Ah]
     add [bp-8],dx
     jae L_1703
     inc word ptr [bp-6]
     jmp short L_1703
L_1717:
     mov bp,temp+4
     jmp word ptr [bp-4]
L_171E:
     call L_132E
L_1721:
     pop dx
     pop cx
     pop ax
     pop ds
     push dx
rcv_memz:
     xchg si,ax
     mov dx,cx
rcv_memz2:
     shr cx,1
     rep movsw
     jae L_1731
     movsb
     clc
L_1731:
     xchg si,ax
     mov cx,cs
     mov ds,cx
     ret
L_1737:
     call L_1769
     jb L_1768
L_173C:
     sub ax,[bp-8]
     sbb dx,[bp-6]
     jb L_1768
     mov cx,ax
     or cx,dx
     je L_1767
     mov bx,ax
     mov cx,dx
     sub ax,[bp+4]
     sbb dx,[bp+6]
     jae L_1768
     mov [bp+4],bx
     mov [bp+6],cx
     mov ax,temp+4
     xchg bp,ax
     mov [bp+8],bx
     mov [bp+0Ah],cx
     xchg bp,ax
L_1767:
     cmc
L_1768:
     ret
L_1769:
     push ds
     lds di,[bp+0]
     les cx,[di+8]
     mov ax,es
     les bx,[di+4]
     mov dx,es
     mov [bp-8],bx
     mov [bp-6],dx
     push ds
     pop es
     pop ds
     or ax,ax
     je L_178E
     or dx,dx
     jne L_17DF
     or bx,bx
     je L_17B2
     jmp short L_1794
L_178E:
     jcxz L_17B2
     or dx,bx
     je L_17B2
L_1794:
     mov ax,bx
     mul cx
     mov [bp-8],ax
     mov [bp-6],dx
     xchg cx,ax
     mov cx,es:[di+6]
     jcxz L_17A8
     call L_17D3
L_17A8:
     xchg bx,ax
     mov cx,es:[di+0Ah]
     jcxz L_17B2
     call L_17D3
L_17B2:
     les dx,es:[di+0Ch]
     mov ax,es
     add [bp-8],dx
     call L_17D9
     xor cx,cx
     mov [bp-1Ch],cx
fseq_len:
     les ax,[si+11h]
     mov dx,es
     shr al,1
     rcl ah,1
     rcl dx,1
     mov al,[si+10h]
     clc
L_17D2:
     ret
L_17D3:
     mul cx
     or dx,dx
     jne L_17DE
L_17D9:
     adc [bp-6],ax
     jae L_17D2
L_17DE:
     pop ax
L_17DF:
     mov al,6
     jmp set_err2
L_17E4:
     call L_1769
     jb L_17FD
L_17E9:
     sub ax,[bp-8]
     sbb dx,[bp-6]
     jb L_17FD
     push bp
     mov bp,temp+4
     sub ax,[bp+8]
     sbb dx,[bp+0Ah]
     pop bp
L_17FD:
     ret
domain_locked:
     mov ax,11h
     jmp set_err2
L_1804:
     les di,[bp+0]
     mov ax,es:[di+0Ch]
     mov dx,es:[di+0Eh]
     mov [bp-8],ax
     mov [bp-6],dx
     mov cx,[bp-14h]
     call find_domz
     jb L_1851
     or di,di
     jne domain_locked
     mov [bp-16h],bx
     xor dh,dh
     mov dl,[bx+10h]
     mov [bp-1Ch],dx
     les di,[bp+0]
     les ax,es:[di+8]
     mov di,bx
     mov bx,[bp-14h]
     mov cx,ds
     call tree_path_es
     jb L_1851
     les di,[di+14h]
     mov [bp-22h],di
     mov [bp-20h],es
     mov [bp-1Eh],cx
     js L_1852
     mov ax,0
     xchg dx,ax
L_1851:
     ret
L_1852:
     mov di,cx
     les di,[bx+di-4]
     mov [bp-1Ah],di
     mov [bp-18h],es
     ret
L_185E:
     call L_1769
     jb L_1851
     mov cx,offset L_18B7
     push cx
L_1867:
     call L_18C1
     jbe L_1876
     mov bx,ax
     mov di,dx
     mov [bp-8],bx
     mov [bp-6],di
L_1876:
     mov [bp+0Ch],bx
     mov [bp+0Eh],di
     mov cx,bx
     or cx,di
     mov [bp+0Ah],cx
     not bx
     not di
     stc
     adc bx,ax
     adc di,dx
     mov [bp+14h],bx
     mov [bp+16h],di
     mov cx,bx
     or cx,di
     mov [bp+8],cx
     or cx,[bp+0Ah]
     mov [bp+1Ah],cx
     mov di,temp+4
     les bx,ss:[di+8]
     mov di,es
     add bx,ax
     adc di,dx
     mov [bp+10h],bx
     mov [bp+12h],di
     mov cx,80h
     ret
L_18B7:
     shr cx,1
     mov [bp+18h],cx
     mov cl,0
     mov [bp+1Ah],cx
L_18C1:
     les bx,[bp-8]
L_18C4:
     mov di,es
cmp2z:
     cmp di,dx
     jne L_18CC
     cmp bx,ax
L_18CC:
     ret
L_18CD:
     call L_1804
     jb L_18CC
     pushf
     call L_1451
     mov dh,al
     add bx,cx
     popf
     jns L_18FD
     or di,di
     jne L_18F7
     or ax,ax
     je L_1905
     cmp ax,[bp-1Ch]
     jae L_18F7
     mov cx,offset L_13FB
     push cx
     mov [bp-8],di
     mov [bp-6],di
     jmp L_14E3
L_18F7:
     mov dh,80h
     or dh,dl
     mov [bx],ax
L_18FD:
     mov [bx+2],dh
     mov dh,0
     jmp save_buf
L_1905:
     mov cx,offset L_1445
     push cx
     mov di,[bp-16h]
     les ax,[di+8]
     mov dx,es
     jmp delement
L_1914:
     xor cx,cx
     mov ah,40h
     int 21h
L_191A:
     ret
L_191B:
     call flush_file
     call fseq_len
     mov cx,[si-0Ah]
     or cl,1
     inc cx
     je L_191A
     call L_1451
L_192D:
     xchg dx,ax
     xchg cx,ax
     call dos_f1
     dw      4200h,L_1914
     jb L_191A
     call L_0572
     xor cx,cx
     jmp fseq_len
L_1940:
     call L_15C3
     dw      L_191B,L_18CD
push_dscf:
     les bx,[bp+di]
     pop cx
     jmp short L_1967
L_194C:
     les bx,[bp+di]
     pop cx
     push word ptr es:[bx+0Eh]
     push word ptr es:[bx+0Ch]
L_1957:
     push word ptr es:[bx+0Ah]
     push word ptr es:[bx+8]
     push word ptr es:[bx+6]
     push word ptr es:[bx+4]
L_1967:
     les bx,es:[bx]
L_196A:
     push es
     push bx
     mov [bp+di],sp
     mov [bp+di+2],ss
     jmp cx
push_dsc_s:
     pop cx
     xor ax,ax
     push ax
     push ax
     jmp short L_1957
L_197A:
     pop cx
     xor dx,dx
     push dx
     push dx
     mov ax,200h
     push dx
     push ax
     les bx,[bp+8]
     push es
     push bx
     mov [bp+0Ah],dx
     mov [bp+8],ax
     les bx,[bp+di]
     jmp short L_196A
ins_file:
     db      0B9h            ;mov cx,#
ins_mem:
     xor cx,cx
     call L_115E
     mov [bp-0Ch],cx
     mov di,0Ch
     les bx,[bp+di]
     mov cx,es
     les ax,es:[bx+0Ch]
     mov dx,es
     and ax,dx
     inc ax
     mov es,cx
     jne L_19BD
     call push_dsc_s
     les bx,[bp+di]
     call setl_0
     jae L_19BD
     jmp L_11A8
L_19BD:
     call chk0
     mov cx,[bp-0Ch]
     call L_1345
     sub sp,18h
     mov si,offset L_15F0
     call L_16D8
     call L_1170
     mov [bp-0Ch],sp
     call L_11AF
     mov si,[bp-14h]
     mov cx,ss:[si+1Ah]
     or cx,cx
     jne L_19E9
L_19E3:
     call L_11DF
     jmp short L_1A22
     nop            ;pad
L_19E9:
     mov di,10h
     les bx,[bp+0Ch]
     call push_dsc_s
     dec ax
     mov dx,ax
     call L_1347
     mov di,[bp-14h]
     les di,ss:[di+0Ch]
     push es
     push di
     mov al,3
     mov ah,2
     call L_11CB
     mov al,3
     mov ah,1
     call L_11D0
     mov al,0
     call L_11E7
     mov di,[bp-14h]
     les di,ss:[di+14h]
     push es
     push di
     mov al,3
     call L_11E8
L_1A22:
     call L_1201
     mov sp,[bp-0Ch]
     mov di,[bp-14h]
     mov cx,ss:[di+18h]
     shl cl,1
     jns L_1A45
     push bp
     mov bp,di
     les ax,[bp-8]
     mov dx,es
     mov si,[bp-12h]
     call dom_0987
     pop bp
     jmp L_13AE
L_1A45:
     jb L_1A4F
     mov bp,di
     mov ax,[bp+10h]
     jmp L_1422
L_1A4F:
     push bp
     mov bp,di
     call L_1A5C
     pop bp
     call L_11A0
     jmp L_144A
L_1A5C:
     mov si,[bp-12h]
     les ax,[bp-6Eh]
     call block_es
     jb L_1ACD
     les di,[bp-8]
     mov [bx+8],di
     mov [bx+0Ah],es
     les di,[bp-6Ah]
     mov [bx+4],di
     mov [bx+6],es
     call save_buf
     jb L_1ACD
     les ax,[bp-22h]
     call block_es
     jb L_1ACD
     add bx,[bp-1Eh]
     les ax,[bp+10h]
     mov dx,es
     les cx,[bp-8]
     mov di,es
     sub cx,ax
     sbb di,dx
     mov [bx-4],cx
     mov [bx-2],di
     jmp L_18F7
L_1AA0:
     xor cx,cx
L_1AA2:
     mov bx,[bp-16h]
     les ax,[bx+4]
     lea di,[bp-6Eh]
     mov dx,es
     or dx,ax
     je L_1AB8
     mov dx,es
     mov bx,ss
     jmp L_0AB7
L_1AB8:
     les ax,[bx]
     push ss
     push di
     mov di,4
     call make_index?_es
     jb L_1ACD
     mov di,[bp-16h]
     mov [di+4],ax
     mov [di+6],dx
L_1ACD:
     ret
L_1ACE:
     mov word ptr [bp-0Ah],offset L_1AD6
     jmp L_1608
L_1AD6:
     les bx,[bp+0]
     mov cx,es:[bx+0Eh]
     sub cx,es:[bx+2]
     jne L_1AE6
     call do_back
L_1AE6:
     cmp cx,[bp-0Ch]
     jae L_1AEE
     mov [bp-0Ch],cx
L_1AEE:
     call L_1643
     mov di,es:[bx+2]
     add es:[bx+2],cx
     les bx,es:[bx+8]
     lea di,[bx+di]
     mov ax,es
     ret
r_cbb:
     call L_115E
     mov di,0Ch
     les bx,[bp+di]
     call push_dsc_s
     call chk0
     mov si,offset L_1ACE
     call L_1339
     sub sp,18h
     mov si,offset L_15F0
     call L_16D8
     call L_1170
     mov [bp-0Ch],sp
     call L_11AF
     jmp L_19E3
L_1B2B:
     mov word ptr [bp-0Ah],offset L_1B33
     jmp L_1700
L_1B33:
     les bx,[bp+0]
     mov di,es:[bx+2]
     add es:[bx+2],cx
     les bx,es:[bx+8]
     lea di,[bx+di]
     jmp L_1721
L_1B47:
     les bx,[bp+0]
     mov cx,es:[bx+0Eh]
     sub cx,es:[bx+2]
     jne L_1B5F
     call do_back
     mov cx,es:[bx+0Ch]
     mov es:[bx+0Eh],cx
L_1B5F:
     jmp L_125A
w_cbb:
     call chk0
     call L_115E
     call L_1347
     mov si,offset L_1B2B
     mov cx,14h
     mov dx,7FF0h
     mov ax,offset L_1B47
     call L_16EF
     mov ax,100h
     call L_11CB
     call L_11DF
     jmp L_16B4
