\ XCOMP.F - кроскомпилатор на NVM: kernel.f -> нов образ на крайното му място ($084C...)
\   домакинът (ядрото, което работи) е от $3000: xt >= HBASE са негови, xt < HBASE са на целта
\   целта се пише направо на крайния адрес (HOFS = 0); целевият речник TT е отделна верига
\   употреба:   LOAD XCOMP.F   LOAD VMSYMS.F   XCOMP kernel.f   XIMAGE SAVE ИМЕ
\   отделни вериги (речници, завършват с 0): ХКОМП думи при интерпретиране (XVC) и при
\   компилиране (XCC), мнемоники на нибълите (XMC), етикети на VM-а (XSC)

0 VALUE TBASE                         \ началото на целевия образ (клетка 0 = CALL COLD) = етикетът FORTH на VM-а
$3000 VALUE HBASE                     \ ядрото-домакин: xt >= HBASE се превеждат по име (XLATE)
0 VALUE TT   0 VALUE TH               \ целта: върхът на речника, H (докато целта е включена, те са в T и H)
0 VALUE HT   0 VALUE HH               \ домакинът: T и H, докато целта е включена
0 VALUE XEND  0 VALUE XDX             \ краят на образа; xt на DONIB в целта

: REGION ( n -- a ) H + DUP TO H 1- 0 OVER C! ;   \ n байта; празна верига = адресът на крайната 0
: AREA ( n -- a ) H SWAP ALLOT ;
0 VAR XVC  0 VAR XCC  0 VAR XMC  0 VAR XSC       \ върховете на веригите
512 REGION XVC !  320 REGION XCC !  400 REGION XMC !  1800 REGION XSC !
2900 REGION VALUE TT0                 \ целевият речник
512 AREA VALUE XPOOL   0 VAR XPP      \ пул: [CALL XCRRUN][k][xt..] / [CALL XEQRUN][n]
1500 AREA VALUE XFW0   0 VAR XFP      \ препратки напред: [адрес][име 8 байта]
80 AREA VALUE XNB0     0 VAR XNP      \ кръпки: клетка 0 на N: = DONIB
64 AREA VALUE XDT0     0 VAR XDP      \ DOES>: [заглавие][кодът след DOES>]
0 VAR XNB 8 CLARY                     \ име с брояч (временно)
0 VAR SCOLD 8 CLARY  0 VAR SH 8 CLARY  0 VAR ST 8 CLARY  0 VAR SFTH 8 CLARY
: >NM ( a -- ) TOKEN? SWAP 8 CMOVE DROP ;  \ името от входа -> a (TBUF се презаписва от следващия токен)
SCOLD >NM COLD  SH >NM H  ST >NM T  SFTH >NM FORTH

\ ---------- търсене ----------
: DFIND ( s v -- xt 1 | s 0 ) 0 (FIND) IF DROP A@ @ 1 EXIT THEN 0 ;   \ v = началото на веригата
: DFINDH ( s v -- xt 1 | s 0 ) 0 SWAP $100 (FIND) 2DROP A@ 0 (FIND) IF DROP A@ @ 1 EXIT THEN 0 ;   \ без най-новия запис (скрит при компилиране)
: XUPT ( -- ) TBUF DUP C@ BEGIN ?DUP WHILE >R 1+ DUP C@ DUP 97 123 WITHIN   \ TBUF -> главни (a..z)
      IF 32 - OVER C! ELSE DROP THEN R> 1- REPEAT DROP ;
: HFINDC ( s -- xt 1 | 0 ) DUP INCB DUP HT 0 (FIND) IF TO FE A@ @ SWAP DECB 1 EXIT THEN DROP DECB 0 ;   \ "име`" у домакина; FE за (OP
: XMAC? ( xt -- f ) XNB0 BEGIN DUP XNP @ U< WHILE 2DUP @ = IF 2DROP -1 EXIT THEN 2 + REPEAT 2DROP 0 ;   \ N: макрос?
: TFIND ( s -- xt 1 | s 0 ) DUP INCB DUP T DFIND   \ в целта: първо N: макросът "име`" (както ' в nibforth), после "име"
   IF DUP XMAC? IF SWAP DECB 1 EXIT THEN THEN
   DROP DUP DECB T DFIND ;
: >XNB ( h -- s ) DUP C@ 7 AND DUP XNB C! SWAP 1+ XNB 1+ ROT CMOVE DROP XNB ;   \ името от заглавие
: XLATE ( xt -- xt' ) DUP HBASE U< IF EXIT THEN   \ xt на домакина -> xt на целта със същото име
   HT
   BEGIN OVER SWAP 2 (FIND) WHILE                    \ ключът е самото xt
      DUP >XNB T DFIND IF NIP NIP EXIT THEN DROP NEXTE
   REPEAT 2DROP -1 ABORT? ;

\ ---------- заглавия ----------
: X=: ( xt -- ) TOKEN? DROP XUPT (=:) ;
: X=H ( -- ) CLOSE ALIGN HERE X=: ;
: X=M ( n xt -- ) TOKEN? DROP XUPT SWAP T 1- DUP TO T C! (=:) 8 T +C! ;
: INCH ( xt 'c -- ) T >R DUP >R @ TO T X=: T R> ! R> TO T ;   \ заглавие (име от входа) във верига
: INCH0 ( xt 'c -- ) T >R DUP >R @ TO T (=:) T R> ! R> TO T ;  \ името е вече в TBUF
: XFC0 ( s -- xt 1 | 2 | xt 3 )               \ FINDC без скриване: заглавието на X: / XC: е в друга верига,
   DUP INCB DUP T 0 (FIND) IF TO FE A@ @ SWAP DECB 1 EXIT THEN   \ а последното име в речника е обикновена дума
   DROP DUP DECB T 0 (FIND) IF TO FE A@ @ 3 EXIT THEN DROP 2 ;
: X: ( -- ) CLOSE ALIGN HERE XVC INCH ['] XFC0 ['] FOUND 2 + ! ;     \ ХКОМП дума при интерпретиране
: XC: ( -- ) CLOSE ALIGN HERE XCC INCH ['] XFC0 ['] FOUND 2 + ! ;    \ ХКОМП дума при компилиране
: XM ( n -- ) XMC INCH ;                        \ мнемоника
: VMSYM ( a -- ) XSC INCH ;                     \ етикет на VM-а

\ ---------- режими (FOUND) ----------
: XFI ( s -- x r ) XUPT XVC @ DFIND IF 1 EXIT THEN DROP 0 ;   \ интерпретиране: ХКОМП дума или число
: XFWD ( -- ) CLOSE H XFP @ ! TBUF XFP @ 2 + 8 CMOVE DROP XFP @ 10 + XFP ! 0 , ;   \ препратка напред
: XFC ( s -- x r ) XUPT                     \ компилиране
   DUP XCC @ DFIND IF NIP 1 EXIT THEN DROP  \ ХКОМП дума (; DOES> TO ...)
   DUP HFINDC IF NIP 1 EXIT THEN            \ "име`" на домакина (IF` DUP` ...)
   DUP T DFINDH IF NIP 3 EXIT THEN 2DROP   \ дума на целта: CALL, (последното име е скрито)
   TOKN NUMBER NIP IF ['] XFWD 1 EXIT THEN 2 ;   \ число, иначе препратка напред
: >XI ['] XFI ['] FOUND 2 + ! ;
: >XC ['] XFC ['] FOUND 2 + ! ;
: XCOMM? ( -- f ) XUPT TBUF XMC @ DFIND IF   \ коментар \ или ( в CODE / M: / масив
      DUP 102 = IF DROP 0 TO LTIB -1 EXIT THEN
      103 = IF ['] ( EXECUTE -1 EXIT THEN 0 EXIT THEN DROP 0 ;
: XTICK ( -- xt ) TOKEN? DROP XUPT TBUF TFIND IF EXIT THEN XSC @ DFIND ABORT?Z ;

\ ---------- CODE / N: ----------
0 VALUE XLAST
: XCEND ( -- ) XLAST 12 = 0= IF 12 OP, THEN CLOSE >XI ;
: XCTOK ( -- ) XCOMM? IF EXIT THEN TBUF XMC @ DFIND IF
      DUP 100 = IF DROP XCEND EXIT THEN
      DUP 101 = IF DROP XCEND EXIT THEN
      DUP 16 < IF DUP TO XLAST OP, EXIT THEN
      16 - ESC, -1 TO XLAST EXIT THEN
   HFINDC ABORT?Z EXECUTE -1 TO XLAST ;
: XFCODE ( s -- xt 1 ) DROP ['] XCTOK 1 ;
: >XCODE ['] XFCODE ['] FOUND 2 + ! -1 TO XLAST ;

\ ---------- M: и масиви ----------
0 VALUE XMS  0 VALUE XBYTE
: XMTOK ( -- ) XCOMM? IF EXIT THEN TOKN OVER C@ 59 = OVER 1 = AND IF 2DROP ALIGN >XI EXIT THEN
   H SWAP DUP >R CMOVE DROP R> ALLOT 32 C, H XMS - 1- XMS C! ;
: XFMAC ( s -- xt 1 ) DROP ['] XMTOK 1 ;
: XATOK ( -- ) XCOMM? IF EXIT THEN TOKN OVER C@ 59 = OVER 1 = AND IF 2DROP XBYTE IF ALIGN THEN >XI EXIT THEN
   NUMBER IF DROP TBUF T DFIND ABORT?Z THEN XBYTE IF C, ELSE , THEN ;
: XFARY ( s -- xt 1 ) DROP ['] XATOK 1 ;
: XARY ( b -- ) TO XBYTE TBUF T DFIND ABORT?Z CALL, CLOSE ['] XFARY ['] FOUND 2 + ! ;
: XNUM ( -- n ) TOKEN? DROP TOKN NUMBER ABORT? ;
: XRNG ( -- ) TBUF T DFIND ABORT?Z CALL, XNUM , XNUM , ;

\ ---------- CREATOR / EQU ----------
: DOESC@ ( h -- a ) XDT0 BEGIN DUP XDP @ U< WHILE 2DUP @ = IF NIP 2 + @ EXIT THEN 4 + REPEAT 2DROP -1 ABORT? 0 ;
: XCRRUN ( x -- ) R> DUP @ CLOSE ALIGN HERE OVER 1- 2* + X=:   \ x ИМЕ N: [методи][xt: основният][x]
   SWAP 2 + SWAP BEGIN ?DUP WHILE >R DUP @ , 2 + R> 1- REPEAT DROP , ;
: XCREG ( -- ) TBUF XVC @ DFIND IF DROP EXIT THEN DROP   \ VALUE CONST ... са вградени: без емулация
   XPP @ >R ['] XCRRUN R@ !
   T >XT 2 + DUP @ 1+ 2* R@ 2 + SWAP DUP >R CMOVE DROP
   R> 2 + R@ + XPP ! R> XVC INCH0 ;
: XEQRUN ( -- ) R> @ LIT, ;
: XVAL ( x set get -- ) >R CLOSE ALIGN XLATE , X=H R> XLATE , , ;
: XMTDN ( n -- ) SAVEH CLOSE ALIGN HERE X=M >XC ;

\ ---------- ХКОМП думи при интерпретиране ----------
X: \ 0 TO LTIB ;
X: ( ['] ( EXECUTE ;
X: : SAVEH X=H >XC ;
X: MTD: SAVEH X=H >XC ;
X: MTD1: 1 XMTDN ;
X: MTD2: 2 XMTDN ;
X: MTD> CLOSE ALIGN HERE >XC ;
X: >, >XC ;
X: CLOSE CLOSE ;
X: HERE CLOSE ALIGN HERE ;
X: , , ;
X: + + ;
X: CLARY H OVER ERASE ALLOT ;
X: ALLOT H OVER ERASE ALLOT ;
X: ' XTICK ;
X: =: X=: ;
X: =M X=M ;
X: TO XTICK 2 + ! ;
X: OPCODE ['] (OP XLATE X=M ;
X: VAR X=H ['] DOVAR CALL, , ;
X: CONST X=H ['] TOGET XLATE , , ;
X: VALUE ['] TOSET ['] TOGET XVAL ;
X: VECTOR ['] TOSET ['] TOGETX XVAL ;
X: POINT ['] SETPOINT ['] TOGETX XVAL ;
X: CODE X=H >XCODE ;
X: N: X=H H XNP @ ! XNP @ 2 + XNP ! 0 , >XCODE ;
X: M: X=H ['] DOTXT CALL, CLOSE H TO XMS 0 C, ['] XFMAC ['] FOUND 2 + ! ;
X: EQU XPP @ >R ['] XEQRUN R@ ! R@ 2 + ! R@ 4 + XPP ! R> XCC INCH ;
X: CREATOR TBUF T 0 (FIND) ABORT?Z DOESC@ >R   \ xt0..xtk-1 k CREATOR ИМЕ ИНИЦ
   X=H R> , DUP , BEGIN ?DUP WHILE SWAP , 1- REPEAT
   XCREG XTICK , ;

\ ---------- ХКОМП думи при компилиране ----------
XC: ; 12 OP, >XI ;
XC: ,< CLOSE >XI ;
XC: DOES> ['] (DOES>) CALL, CLOSE T XDP @ ! H XDP @ 2 + ! XDP @ 4 + XDP ! ;
XC: ," CLOSE 34 ,STR ;
XC: RECURSE T >XT CALL, ;
XC: : X=H ;
XC: MTD: X=H ;
XC: MTD1: 1 CLOSE ALIGN HERE X=M ;
XC: MTD2: 2 CLOSE ALIGN HERE X=M ;
XC: TO XTICK 2 - CALL, ;
XC: ['] XTICK LIT, ;
XC: (<=.<? XRNG ;
XC: (D<=.<? XRNG ;
XC: (LARY 0 XARY ;
XC: (WARY 0 XARY ;
XC: (BARY 1 XARY ;
XC: CODE> -1 ABORT? ;

\ ---------- мнемоники (CODE / N:) ----------
0 XM QJMP  1 XM QP2D  2 XM QDROP  3 XM QNND  4 XM QIF  5 XM QXOR  6 XM QDUP  7 XM QPOP
8 XM QIFM  9 XM QRSTP  10 XM QPSH  11 XM QRLDP  12 XM QRET  13 XM QXR  14 XM Q1P  15 XM QRDROP
0 XM (>  4 XM (IF  8 XM (IF-  12 XM (X
16 XM QPARS  17 XM QCMP  18 XM QCMOVEU  19 XM QCMOVE  20 XM QA@  21 XM QA!  22 XM QEX  23 XM QU<
24 XM QFIND  25 XM QC!R-  26 XM QK  27 XM QC!R+  28 XM QC@R+  29 XM Q+*  30 XM Q!R-  31 XM Q-/
100 XM END-CODE  101 XM ;  102 XM \  103 XM (

\ ---------- край ----------
: XKEEP? ( h -- f ) DUP C@ 7 AND 0= IF DROP -1 EXIT THEN     \ "`..." отпада, освен методите (тип 3)
   DUP 1+ C@ 96 = 0= IF DROP -1 EXIT THEN C@ $F8 AND 24 = ;
: XGLUE ( -- g ) CLOSE ALIGN H 0 , T       \ [n][записите][0] на H, както в nibforth
   BEGIN DUP C@ WHILE
      DUP XKEEP? IF DUP NEXTE OVER - >R DUP H R@ CMOVE DROP R> ALLOT THEN NEXTE
   REPEAT DROP 0 C, H OVER - 2 - OVER ! ;
: XFINISH ( -- ) CLOSE ALIGN
   SCOLD T DFIND ABORT?Z TBASE !                     \ клетка 0 = CALL COLD
   ['] DONIB XLATE TO XDX
   XNB0 BEGIN DUP XNP @ U< WHILE XDX OVER @ ! 2 + REPEAT DROP
   XFW0 BEGIN DUP XFP @ U< WHILE                      \ препратките напред
      DUP 2 + TFIND ABORT?Z DUP @ XDX = IF 2 + THEN OVER @ ! 10 +
   REPEAT DROP
   XGLUE SH T DFIND ABORT?Z 2 + !  $8000 ST T DFIND ABORT?Z 2 + !
   H TO XEND ;
: >HST ( -- ) H TO TH T TO TT HH TO H HT TO T ['] NOOP TO XLT ['] (ERRV) TO ERRV ,<` ;
: XERR ( a n -- ) >HST (ERRV) ;
: >TGT ( -- ) H TO HH T TO HT TH TO H TT TO T
   ['] XLATE TO XLT ['] XERR TO ERRV >XI ;
: XCOMP ( "src" -- ) BL 80 PARS<
   SFTH XSC @ DFIND ABORT?Z TO TBASE  \ от VMSYMS.F
   TT0 TO TT TBASE 2 + TO TH XPOOL XPP ! XFW0 XFP ! XNB0 XNP ! XDT0 XDP !
   >TGT INCLUDE XFINISH >HST ;
: XIMAGE ( -- a n ) TBASE XEND OVER - ;
