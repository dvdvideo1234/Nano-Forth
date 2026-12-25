; SCRCOPY.ASM - възстановен изходен текст на SCRCOPY.COM (903 байта)
; Разкопан с ndisasm, проверен с TASM + TLINK /t: дава същия файл байт по байт.
;
; Какво прави: резидентна програма (TSR) за DOS 2.0+.
;   SCRCOPY [път]ИМЕ  - запомня пълното име на файла и остава в паметта.
;   Alt + сив 5 (скан код 4Ch) - добавя текущия текстов екран към файла:
;   всеки ред - CR LF + знаците без крайните интервали; 1Ah става FFh.
;   Повторно пускане само сменя името на файла в резидентното копие.
;
; Сборка:  tasm /C /LA SCRCOPY.ASM
;          tlink /x /t SCRCOPY.OBJ
;
; Особености:
;   - стари вектори се пазят направо в операндите на CALL FAR / JMP FAR
;     (самопроменящ се код), както и SS:SP при снимката;
;   - стекът по време на снимката е в PSP (CS:0000..00B3);
;   - редът се строи от CS:0002, а CS:0000 съдържа 0D0Ah (подпис на
;     резидентното копие), така че запис от CS:0000 дава CR LF + реда;
;   - името на файла е в PSP:00B4 (на мястото на командния ред).

PSPSIG  equ     0000h           ; 0D0Ah - подпис на резидентното копие
LINEBUF equ     0002h           ; буфер за ред (след CR LF)
STKTOP  equ     00B4h           ; връх на стека при снимката
FNAME   equ     00B4h           ; пълно име на файла (ASCIIZ)

KEYCODE equ     4Ch             ; сив 5 на цифровия блок (натискане)

code    segment byte public
        assume  cs:code, ds:code, es:code, ss:code
        org     100h

start:  jmp     install

; ------------------------------------------------------------------
; Данни
; ------------------------------------------------------------------
hotkey  db      KEYCODE         ; 0103 скан код на горещия клавиш
busy    db      0               ; 0104 флагове: 1=INT13 2=INT25 4=INT26
                                ;      8=INT21 (опасна функция) 10h=INT9
delay   db      0               ; 0105 брояч на тактове до разрешение
request db      0               ; 0106 1 = поискана снимка
active  db      0               ; 0107 1 = снимката върви / инсталиране
indos   dd      0               ; 0108 адрес на флага InDOS (INT21/34h)
old23   dd      0               ; 010C стар INT 23h (Ctrl-Break)
old24   dd      0               ; 0110 стар INT 24h (критична грешка)

; ------------------------------------------------------------------
; INT 08h - таймер: прави снимката, когато е безопасно
; ------------------------------------------------------------------
int08:  pushf
        db      9Ah             ; CALL FAR стар INT 08h
old08   dd      0               ; 0116
        cmp     cs:delay,0
        jz      i08_1
        dec     cs:delay
        iret
i08_1:  cmp     cs:active,0
        jz      i08_2
        iret
i08_2:  push    ds
        push    bx
        lds     bx,cs:indos
        mov     bl,[bx]
        or      bl,bl
        pop     bx
        pop     ds
        jz      i08_3
        iret
i08_3:  cmp     cs:request,1
        jz      i08_4
        iret
i08_4:  mov     cs:active,1
        call    snap
        mov     cs:delay,9
        mov     cs:request,0
        mov     cs:active,0
        iret

; ------------------------------------------------------------------
; INT 09h - клавиатура: Alt + сив 5 иска снимка и поглъща клавиша
; ------------------------------------------------------------------
int09:  or      cs:busy,10h
        sti
        push    ax
        in      al,60h
        mov     ah,al
        cmp     al,cs:hotkey
        jz      i09_key
i09_old:
        pop     ax
        pushf
        cli
        db      9Ah             ; CALL FAR стар INT 09h
old09   dd      0               ; 017D
        and     cs:busy,0EFh
        iret
i09_key:
        xor     ax,ax
        push    ds
        mov     ds,ax
        mov     al,ds:[0417h]   ; флагове на клавиатурата в BIOS
        pop     ds
        and     al,08h          ; Alt натиснат?
        jz      i09_old
        mov     cs:request,1
        in      al,61h          ; потвърждение към клавиатурата
        mov     ah,al
        or      al,80h
        out     61h,al
        xchg    ah,al
        out     61h,al
        mov     al,20h          ; EOI
        out     20h,al
        pop     ax
        and     cs:busy,0EFh
dummy:  iret                    ; 01B2 - и за INT 23h / 24h по време на снимката

; ------------------------------------------------------------------
; INT 13h - диск (BIOS): поне 6 такта пауза след достъп
; ------------------------------------------------------------------
int13:  pushf
        or      cs:busy,01h
        cmp     cs:delay,6
        jnb     i13_1
        mov     cs:delay,6
i13_1:  popf
        pushf
        db      9Ah             ; CALL FAR стар INT 13h
old13   dd      0               ; 01CB
        pushf
        and     cs:busy,0FEh
        popf
        sti
        retf    2

; ------------------------------------------------------------------
; Таблици за INT 21h
; ------------------------------------------------------------------
bitmsk  db      01h,02h,04h,08h,10h,20h,40h,80h        ; 01DB
; 01E3: по един бит за функции 00h..63h (индекс = (AH+40h) shr 3)
; бит = 1 -> функцията се смята за "заета" (флаг 8 в busy)
fnmap   db      00h,0E4h,0FFh,0FFh,0BFh,7Fh,0C1h,0FFh
        db      0FDh,0C0h,0D0h,1Eh,00h

; ------------------------------------------------------------------
; INT 21h - DOS
;   AH=0Ah: чака клавиш с INT21/0Bh, за да може снимката да мине
;   и докато DOS чака вход на командния ред.
; ------------------------------------------------------------------
int21:  sti
        pushf
        cmp     ah,63h
        ja      i21_chain
        cmp     ah,0Ah
        jnz     i21_map
i21_wait:
        push    ax
        mov     ah,0Bh
        int     21h
        cmp     al,0
        pop     ax
        jnz     i21_map
        push    cx
        mov     cx,32C8h
i21_dly:
        loop    i21_dly
        pop     cx
        jmp     short i21_wait
i21_map:
        push    ax
        push    bx
        mov     al,7
        add     ah,40h
        and     al,ah
        mov     bx,offset bitmsk
        db      2Eh             ; CS:
        xlat
        xchg    al,ah
        shr     al,1
        shr     al,1
        shr     al,1
        db      2Eh             ; CS:
        xlat
        and     al,ah
        pop     bx
        pop     ax
        jz      i21_chain
        or      cs:busy,08h
        popf
        pushf
        push    cs
        call    i21_old         ; симулира INT към стария вектор
        sti
        pushf
        and     cs:busy,0F7h
        popf
        retf    2
i21_chain:
        popf
i21_old:
        db      0EAh            ; JMP FAR стар INT 21h
old21   dd      0               ; 0247

; ------------------------------------------------------------------
; INT 25h / INT 26h - абсолютно четене / запис на диск
; ------------------------------------------------------------------
int25:  pushf
        or      cs:busy,02h
        popf
        db      9Ah             ; CALL FAR стар INT 25h
old25   dd      0               ; 0254
        pushf
        and     cs:busy,0FDh
        popf
        retf

int26:  pushf
        or      cs:busy,04h
        popf
        db      9Ah             ; CALL FAR стар INT 26h
old26   dd      0               ; 026A
        pushf
        and     cs:busy,0FBh
        popf
        retf

; ------------------------------------------------------------------
; Снимка на екрана - добавя текущата текстова страница към файла
; ------------------------------------------------------------------
snap:   mov     cs:request,0
        sti
        push    es
        push    ds
        push    ax
        push    bx
        push    cx
        push    dx
        push    si
        push    di
        push    bp
        call    setvec
        db      23h
        dw      offset old23, offset dummy
        call    setvec
        db      24h
        dw      offset old24, offset dummy
        cli
        mov     cs:oldsp,sp
        mov     cs:oldss,ss
        mov     dx,cs
        mov     ss,dx
        mov     sp,STKTOP
        sti
        xor     bx,bx
        mov     bp,bx
        mov     ds,bx
        cld
        mov     si,0449h        ; BIOS: видео режим
        mov     bh,0B0h
        lodsb
        cmp     al,7            ; монохромен -> B000h
        jz      sn_seg
        mov     bh,0B8h
        cmp     al,3            ; текстов 0..3 -> B800h, иначе нищо
        ja      sn_done
sn_seg: mov     es,bx
        lodsw                   ; 044A: колони
        mov     bp,ax
        xchg    ax,cx
        lodsw                   ; 044C: размер на страницата в байтове
        div     cl
        mov     ah,0
        shr     ax,1            ; редове = размер / колони / 2
        xchg    ax,di
        lodsw                   ; 044E: начало на текущата страница
        xchg    ax,si
        mov     ds,dx
        mov     dx,FNAME
        mov     ax,3D01h        ; отвори за запис
        int     21h
        jc      sn_done
        xchg    ax,bx
        mov     ax,4202h        ; към края на файла
        xor     cx,cx
        xor     dx,dx
        int     21h
        jc      sn_done
sn_row: mov     cx,bp
        push    di
        push    ds
        push    es
        pop     ds              ; DS = видео
        pop     es              ; ES = CS
        mov     di,LINEBUF
        cld
sn_chr: lodsw
        cmp     al,1Ah          ; EOF знак -> FFh
        jnz     sn_put
        mov     al,0FFh
sn_put: stosb
        loop    sn_chr
        lea     cx,[bp+2]
        std
        mov     al,' '          ; махни крайните интервали
        dec     di
        repe    scasb
        inc     cx
        xor     dx,dx           ; пиши от CS:0000 = CR LF + реда
        push    ds
        push    es
        pop     ds
        pop     es
        mov     ah,40h
        int     21h
        pop     di
        dec     di
        jnz     sn_row
        mov     ah,3Eh          ; затвори
        int     21h
sn_done:
        call    resvec
        db      23h
        dw      offset old23
        call    resvec
        db      24h
        dw      offset old24
        cli
        mov     ax,0
oldss   equ     word ptr $-2    ; 0328 - записва се от snap
        mov     ss,ax
        mov     sp,0
oldsp   equ     word ptr $-2    ; 032D - записва се от snap
        sti
        pop     bp
        pop     di
        pop     si
        pop     dx
        pop     cx
        pop     bx
        pop     ax
        pop     ds
        pop     es
        ret

; ------------------------------------------------------------------
; setvec: CALL setvec / db int / dw стар, нов
;   пази стария вектор в "стар" и слага CS:нов
; resvec: CALL resvec / db int / dw стар
;   връща вектора от "стар"
; ------------------------------------------------------------------
setvec: call    vecpar
        mov     dx,ax
        int     21h             ; AH=35h: ES:BX = стар вектор
        lodsw
        xchg    ax,bx
        mov     [bx],ax
        mov     [bx+2],es
        lodsw
        jmp     short vecset

resvec: call    vecpar
        xchg    ax,dx
        lodsw
        xchg    ax,bx
        lds     ax,[bx]
vecset: xchg    ax,dx
        mov     ah,25h
        int     21h
        pop     ds
        pop     es
        push    si              ; връщане след данните
        ret

vecpar: pop     ax              ; адрес на връщане в setvec/resvec
        pop     si              ; адрес на данните след CALL
        cld
        push    es
        push    ds
        push    ax
        mov     ax,cs
        mov     ds,ax
        lodsb                   ; номер на прекъсването
        mov     ah,35h
        ret

; ------------------------------------------------------------------
; Инсталиране (паметта оттук нататък се освобождава от INT 27h)
; ------------------------------------------------------------------
install:
        mov     ah,30h          ; версия на DOS
        int     21h
        xchg    al,ah
        cmp     ax,0200h
        ja      in_ok
in_quit:
        int     20h
in_ok:  mov     ah,34h          ; адрес на InDOS
        int     21h
        push    cs
        pop     ds
        mov     word ptr indos,bx
        mov     word ptr indos+2,es
        mov     ah,19h          ; текущо устройство
        int     21h
        add     al,'A'
        mov     path,al
        mov     dl,0
        mov     ah,47h          ; текуща папка -> path+3
        mov     si,offset path+3
        int     21h
        mov     di,si
        cmp     byte ptr [si],0
        jz      in_arg
        call    strcpy          ; DI -> края на папката
        mov     al,'\'
        stosb
in_arg: mov     si,81h          ; командния ред
in_skp: lodsb
        cmp     al,0Dh
        jz      in_quit         ; няма име -> изход
        cmp     al,' '
        jbe     in_skp
        dec     si
        push    si
in_end: lodsb
        cmp     al,' '
        ja      in_end
        mov     byte ptr [si-1],0
        pop     si
        call    strcpy          ; добави името
        mov     dx,FNAME
        mov     si,offset path
        mov     di,dx
        call    strcpy0         ; пълното име -> PSP:00B4
        mov     ax,3D01h        ; има ли го?
        int     21h
        jnb     in_have
        mov     ah,3Ch          ; не - създай
        xor     cx,cx
        int     21h
        jc      in_quit
in_have:
        xchg    ax,bx
        mov     ah,3Eh
        int     21h
; търси резидентно копие надолу в паметта
        mov     dx,0A0Dh
        mov     ax,word ptr ds:[100h]
        mov     bx,word ptr ds:[102h]
        mov     cx,cs
        mov     es,cx
in_scan:
        mov     ds,cx
        cmp     ds:[PSPSIG],dx
        jnz     in_next
        cmp     ds:[100h],ax
        jnz     in_next
        cmp     ds:[102h],bx
        jnz     in_next
        dec     cx              ; MCB е на CX-1
        push    cx
        inc     cx
        pop     ds
        cmp     ds:[1],cx       ; собственик = този сегмент?
        jnz     in_next
        cmp     byte ptr ds:[0],'M'
        jnz     in_next
        push    es              ; намерено - смени само името
        mov     es,cx
        pop     ds
        mov     si,FNAME
        mov     di,si
        call    strcpy0
        int     20h
in_next:
        loop    in_scan
; няма копие - остани резидентна
        push    cs
        pop     ds
        mov     ds:[PSPSIG],dx  ; подпис 0D0Ah
        mov     ds:[80h],dx     ; командният ред вече не трябва
        mov     es,ds:[2Ch]     ; освободи средата
        mov     ah,49h
        int     21h
        mov     cs:active,1
        call    setvec
        db      08h
        dw      offset old08, offset int08
        call    setvec
        db      09h
        dw      offset old09, offset int09
        call    setvec
        db      21h
        dw      offset old21, offset int21
        call    setvec
        db      13h
        dw      offset old13, offset int13
        call    setvec
        db      25h
        dw      offset old25, offset int25
        call    setvec
        db      26h
        dw      offset old26, offset int26
        mov     cs:active,0
        mov     dx,offset install
        int     27h             ; остани до install

; strcpy: DS=ES=CS, копира [SI] в [DI] до 0 включително, DI сочи 0-та
strcpy: mov     ax,cs
        mov     ds,ax
        mov     es,ax
strcpy0:
        cld
sc_lp:  lodsb
        stosb
        or      al,al
        jnz     sc_lp
        dec     di
        ret

path    db      'A:\',0         ; 0483 буква на устройство + папка + име

code    ends
        end     start
