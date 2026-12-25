; ARM_MAIN.ASM  --  reconstructed from ARM_R.COM (FOI Archive Manager ArM v.8.00, 1995-96)
;
; Covers the last module of the file: addresses 2883h..2C69h (999 bytes) =
;   int 2Fh handler (try), start-up / installer, option parser, helper procs.
; The code below was re-assembled (with TASM-style encodings) and compared with the
; original: all 999 bytes are IDENTICAL.
;
; TASM encodings seen in the original (needed for a byte-exact result):
;   * mov/add/or/and/sub/xor/cmp/xchg reg,reg use the "reg <- r/m" form (8Ah/8Bh, 02h/03h, 0Ah/0Bh, ...)
;   * ALU acc,imm (add ax,8 / sub ax,8) use the long accumulator form 05h/2Dh + imm16
;   * a forward "jmp" that fits in short range is "jmp short" + one extra nop (single-pass TASM)
;
; Labels not defined here (other modules; address = place in ARM_R.COM):
;   intro=2573h upcase_name=1ECDh div_mod=098Eh init_list=0967h zero_fill=0307h
;   sub_1e4e=1E4Eh sub_1fce=1FCEh set_int2f=1FC7h end_mark=0714h
;   maxdomains=0146h (word, option /D)  stack_offs=2616h (imm of mov sp,stack_size in intro, option /S)
; From ARM_INI: my_int=2Fh present_cod=0 quit_cod=2 buf_len=20Ah frec_siz=2Ah ufrec_siz=0Ah
;
try:
        cmp     ah,0F1h             ; 2883
my_process      = $-1
        je      ours                ; 2886
        db      0EAh                ; jmp far to the old int 2Fh vector
v_old   dd      0
ours:
        push    bp                  ; 288D
        mov     bp,sp               ; 288E
        and     byte ptr [bp+6],0FEh; 2890
        push    es                  ; 2894
        push    bx                  ; 2895
        push    si                  ; 2896
        push    di                  ; 2897
        push    dx                  ; 2898
        push    cx                  ; 2899
        push    cs                  ; 289A
        call    intro               ; 289B
patch_disp      = $-2
        adc     byte ptr [bp+6],0   ; 289E
        pop     bp                  ; 28A2
        iret                        ; 28A3
res_end:
dos_old:
        call    msg_exit            ; 28A4
        db      0Dh,0Ah,' DOS Version Is Rather Old',0Dh,0Ah,0Ah
        db      'It must be 5.00 and Higher !$'; 28A7
start:
        mov     si,80h              ; 28E3
        lodsb                       ; 28E6
        xchg    cx,ax               ; 28E7
        mov     di,si               ; 28E8
        call    upcase_name         ; 28EA
        mov     ah,30h              ; 28ED
        int     21h                 ; 28EF
        cmp     al,5                ; 28F1
        jb      dos_old             ; 28F3
        mov     si,81h              ; 28F5
L_28F8:
        call    parse_opts          ; 28F8
        cmp     al,0Dh              ; 28FB
        jne     L_28F8              ; 28FD
        mov     ah,byte ptr cs:[my_process]; 28FF
        mov     al,present_cod      ; 2904
        int     2Fh                 ; 2906
        cmp     al,0FFh             ; 2908
        jne     install             ; 290A
        jmp     uninstall           ; 290C
msg_removed:
        call    msg_ret             ; 290F
        db      'FOI Archive Manager ArM v.8.00 has been removed from memory !$'; 2912
msg_cant_inst:
        call    msg_exit            ; 2950
        db      0Dh,0Ah,'FOI ArM v.8.00 Can not be installed',0Dh,0Ah,'$'; 2953
install:
        dec     al                  ; 297B
        jns     msg_cant_inst       ; 297D
        push    cs                  ; 297F
        pop     es                  ; 2980
        mov     ax,[patch_imm]      ; 2981
        xchg    word ptr [patch_disp],ax; 2984
        mov     [patch_imm],ax      ; 2988
        cld                         ; 298B
        mov     ax,offset res_end   ; 298C
        mov     [free_start],ax     ; 298F
        mov     ax,[maxfiles]       ; 2992
        add     ax,word ptr [maxunopened]; 2995
        inc     ax                  ; 2999
        mov     [v_2aac],ax         ; 299A
        mul     word ptr [v_2aae]   ; 299D
        add     ax,8                ; 29A1
        mov     [142h],ax           ; 29A4
        mov     ax,[maxdomains]     ; 29A7
        inc     ax                  ; 29AA
        mov     bx,6                ; 29AB
        call    ceil_div            ; 29AE
        mov     [148h],ax           ; 29B1
        inc     ax                  ; 29B4
        mul     word ptr [maxfiles] ; 29B5
        mov     [maxdomains],ax     ; 29B9
        inc     ax                  ; 29BC
        inc     ax                  ; 29BD
        add     ax,word ptr [maxbuffers]; 29BE
        mov     di,ax               ; 29C2
        mov     al,byte ptr [maxfiles]; 29C4
        mov     ah,frec_siz         ; 29C7
        mul     ah                  ; 29C9
        push    ax                  ; 29CB
        mov     al,byte ptr [maxunopened]; 29CC
        mov     ah,ufrec_siz        ; 29CF
        mul     ah                  ; 29D1
        pop     bx                  ; 29D3
        add     ax,bx               ; 29D4
        add     ax,word ptr [free_start]; 29D6
        push    ax                  ; 29DA
        mov     bx,buf_len          ; 29DB
        neg     ax                  ; 29DE
        xor     dx,dx               ; 29E0
        div     bx                  ; 29E2
        cmp     di,ax               ; 29E4
        jbe     L_29EB              ; 29E6
        jmp     short msg_nomem     ; 29E8
        nop                         ; 29EA
L_29EB:
        mov     word ptr [134h],cs  ; 29EB
        mov     ax,di               ; 29EF
        mul     bx                  ; 29F1
        pop     dx                  ; 29F3
        add     ax,dx               ; 29F4
        mov     di,2A64h            ; 29F6
        call    para_add2           ; 29F9
        mov     word ptr [259Ah],di ; 29FC
        mov     di,offset stack_offs; 2A00
        call    para_add            ; 2A03
        mov     word ptr [144h],di  ; 2A06
        mov     di,142h             ; 2A0A
        call    para_add            ; 2A0D
        cmp     word ptr [2],di     ; 2A10
        jae     mem_ok              ; 2A14
msg_nomem:
        call    msg_exit            ; 2A16
        db      0Dh,0Ah,'Not enouf memory$'; 2A19
mem_ok:
        mov     ax,[142h]           ; 2A2C
        sub     ax,8                ; 2A2F
        mov     [142h],ax           ; 2A32
        add     ax,4                ; 2A35
        mov     [v_2ab0],ax         ; 2A38
        call    finish              ; 2A3B
        mov     cx,offset intro     ; 2A3E
        push    cx                  ; 2A41
        push    ds                  ; 2A42
        push    ax                  ; 2A43
        mov     bx,offset sub_1fce  ; 2A44
        push    bx                  ; 2A47
        push    cs                  ; 2A48
        pop     ds                  ; 2A49
        mov     ax,0D7BEh           ; 2A4A
patch_imm       = $-2
        mov     [patch_disp],ax     ; 2A4D
        call    run_init            ; 2A50
        mov     si,offset init_list ; 2A53
        mov     cx,si               ; 2A56
        xchg    cx,ax               ; 2A58
        mov     di,offset sub_1e4e  ; 2A59
        call    di                  ; 2A5C
        mov     bx,offset res_end   ; 2A5E
free_start      = $-2
        mov     di,bx               ; 2A61
        mov     ax,0FFFFh           ; 2A63
        call    L_2A78              ; 2A66
        call    mk_buflist          ; 2A69
        call    mk_fileslist        ; 2A6C
        call    mk_unoplist         ; 2A6F
        mov     di,5Ch              ; 2A72
        mov     ax,100h             ; 2A75
L_2A78:
        sub     ax,di               ; 2A78
        xchg    cx,ax               ; 2A7A
        mov     ax,offset zero_fill ; 2A7B
        jmp     ax                  ; 2A7E
mk_buflist:
        call    si                  ; 2A80
maxbuffers  dw      20    ; 2A82
        dw      buf_len             
        dw      138h                
mk_fileslist:
        call    si                  ; 2A88
maxfiles    dw      5    ; 2A8A
        dw      frec_siz            
        dw      1ACh                
mk_unoplist:
        call    si                  ; 2A90
maxunopened dw      5    ; 2A92
        dw      ufrec_siz           
        dw      1C3h                
run_init:
        call    pop_ret             ; 2A98
        push    ax                  ; 2A9B
        xor     ax,ax               ; 2A9C
        mov     di,ax               ; 2A9E
        mov     bx,ax               ; 2AA0
        cld                         ; 2AA2
        lea     ax,[si+8]           ; 2AA3
        call    L_2A78              ; 2AA6
        pop     ax                  ; 2AA9
        call    ax                  ; 2AAA
v_2aac      dw      0           ; 2AAC
v_2aae      dw      66h         ; 2AAE
v_2ab0      dw      0           ; 2AB0
pop_ret:
        pop     ax                  ; 2AB2
        ret                         ; 2AB3
finish:
        push    ds                  ; 2AB4
        cld                         ; 2AB5
        pop     es                  ; 2AB6
        mov     di,5Ch              ; 2AB7
        pop     si                  ; 2ABA
        mov     cx,word ptr [si-2]  ; 2ABB
        rep     movsb               ; 2ABE
        call    msg_resident        ; 2AC0
        mov     es,word ptr [2Ch]   ; 2AC3
        mov     ah,49h              ; 2AC7
        int     21h                 ; 2AC9
        mov     ax,3500h+my_int     ; 2ACB
        int     21h                 ; 2ACE
        mov     word ptr [v_old],bx ; 2AD0
        mov     word ptr [v_old+2],es; 2AD4
        mov     dx,offset try       ; 2AD8
        call    set_int2f           ; 2ADB
        mov     dx,0                ; 2ADE
res_paras       = $-2
        mov     ax,3100h            ; 2AE1
        int     21h                 ; 2AE4
msg_resident:
        call    msg_ret             ; 2AE6
        db      'FOI Archive Manager ArM v.8.00 Remains Resident In Memory !$'; 2AE9
uninstall:
        mov     ah,byte ptr cs:[my_process]; 2B25
        mov     al,quit_cod         ; 2B2A
        int     2Fh                 ; 2B2C
        jae     quit_ok             ; 2B2E
msg_noquit:
        call    msg_exit            ; 2B30
        db      'ArM v.8.00 can not release memory ocupied,',0Dh,0Ah,0Ah,7
        db      'Remove any resident programs Above ArM !$'; 2B33
quit_ok:
        mov     es,ax               ; 2B8A
        mov     ah,49h              ; 2B8C
        int     21h                 ; 2B8E
        call    msg_removed         ; 2B90
        int     20h                 ; 2B93
parse_opts:
        call    getc                ; 2B95
        cmp     al,20h              ; 2B98
        je      parse_opts          ; 2B9A
        cmp     al,2Fh              ; 2B9C
        jne     L_2C09              ; 2B9E
        xor     dx,dx               ; 2BA0
        mov     ah,0                ; 2BA2
L_2BA4:
        call    getc                ; 2BA4
        call    digit               ; 2BA7
        jb      L_2BB8              ; 2BAA
        push    ax                  ; 2BAC
        mov     ax,0Ah              ; 2BAD
        mul     dx                  ; 2BB0
        xchg    dx,ax               ; 2BB2
        pop     ax                  ; 2BB3
        add     dx,ax               ; 2BB4
        jmp     short L_2BA4        ; 2BB6
L_2BB8:
        cmp     al,55h              ; 2BB8
        jne     L_2BC5              ; 2BBA
        call    clamp_store         ; 2BBC
        dw      4,10,offset maxunopened; 2BBF
L_2BC5:
        cmp     al,46h              ; 2BC5
        jne     L_2BD2              ; 2BC7
        call    clamp_store         ; 2BC9
        dw      6,16,offset maxfiles; 2BCC
L_2BD2:
        cmp     al,44h              ; 2BD2
        jne     L_2BDF              ; 2BD4
        call    clamp_store         ; 2BD6
        dw      5,23,offset maxdomains; 2BD9
L_2BDF:
        cmp     al,42h              ; 2BDF
        jne     L_2BEC              ; 2BE1
        call    clamp_store         ; 2BE3
        dw      4,128,offset maxbuffers; 2BE6
L_2BEC:
        cmp     al,53h              ; 2BEC
        jne     L_2BF9              ; 2BEE
        call    clamp_store         ; 2BF0
        dw      512,3072,offset stack_offs; 2BF3
L_2BF9:
        cmp     al,4Dh              ; 2BF9
        jne     L_2C09              ; 2BFB
        mov     byte ptr [silent_flag],ah; 2BFD
        ret                         ; 2C01
getc:
        lodsb                       ; 2C02
        cmp     al,0Dh              ; 2C03
        jne     L_2C09              ; 2C05
        inc     sp                  ; 2C07
        inc     sp                  ; 2C08
L_2C09:
        ret                         ; 2C09
clamp_store:
        pop     di                  ; 2C0A
        push    word ptr [di]       ; 2C0B
        cmp     dx,word ptr [di]    ; 2C0D
        inc     di                  ; 2C0F
        inc     di                  ; 2C10
        jb      L_2C1B              ; 2C11
        inc     sp                  ; 2C13
        inc     sp                  ; 2C14
        push    word ptr [di]       ; 2C15
        cmp     dx,word ptr [di]    ; 2C17
        jbe     L_2C1D              ; 2C19
L_2C1B:
        pop     dx                  ; 2C1B
        push    dx                  ; 2C1C
L_2C1D:
        inc     sp                  ; 2C1D
        inc     sp                  ; 2C1E
        mov     di,word ptr [di+2]  ; 2C1F
        mov     word ptr [di],dx    ; 2C22
        ret                         ; 2C24
msg_ret:
        mov     ah,1                ; 2C25
silent_flag     = $-1
        sahf                        ; 2C27
        mov     al,0F9h             ; 2C28
        pop     dx                  ; 2C2A
        jae     ret_stc             ; 2C2B
print_str:
        mov     ah,9                ; 2C2D
        int     21h                 ; 2C2F
ret_stc:
        stc                         ; 2C31
        ret                         ; 2C32
digit:
        cmp     al,3Ah              ; 2C33
        jae     ret_stc             ; 2C35
        cmp     al,30h              ; 2C37
        jb      L_2C3D              ; 2C39
        sub     al,30h              ; 2C3B
L_2C3D:
        ret                         ; 2C3D
msg_exit:
        pop     dx                  ; 2C3E
        call    print_str           ; 2C3F
        int     20h                 ; 2C42
para_add:
        mov     ax,word ptr [di]    ; 2C44
para_add2:
        add     ax,0Fh              ; 2C46
        rcr     ax,1                ; 2C49
        mov     cl,3                ; 2C4B
        shr     ax,cl               ; 2C4D
        inc     cx                  ; 2C4F
        push    ax                  ; 2C50
        shl     ax,cl               ; 2C51
        mov     word ptr [di],ax    ; 2C53
        pop     ax                  ; 2C55
        add     word ptr [res_paras],ax; 2C56
        mov     di,cs               ; 2C5A
        add     di,word ptr [res_paras]; 2C5C
        ret                         ; 2C60
ceil_div:
        xor     dx,dx               ; 2C61
        call    div_mod             ; 2C63
        jcxz    L_2C69              ; 2C66
        inc     ax                  ; 2C68
L_2C69:
        ret                         ; 2C69

