program SCRTXT; {generate text from com file}

USES FILIB, STRLIB, baselib{, Strings, WinDos};

  VAR
      FNAME, NoExtName: STRING;
      fExt: str7;
      tls: LONGSTR;
      bodysz: word;

  function GetLine(var ls: longstr; size: byte): string;
  var aline: string;
  begin
    with ls do begin
      if size > rem then  size := rem;
      aline :=   MkStr(cp^,size);
      getLine := aline;
      cp := cp + size;
      rem := rem - size;
    end;
  end;

  function ChkForBody(ls: longstr): word;
    var aline, anonCtrl: str85;
       old, start, cnt: word; isCtrl: boolean;
  begin start := ls.rem;
    repeat isCtrl := false;  old := ls.rem;
    for cnt := 1 to 16 do begin
      aline := GetLine(ls, 64);
      anonCtrl := fixblanks(aline);
      isCtrl := isCtrl or (aline <> anonCtrl);
    end;
    until not  isCtrl;
    ChkForBody := start - old;
  end;

  procedure writeBody(name: string; adrs: pointer; cnt: word);
  var ls: longstr; fo_bdy: text;
  begin
    setLstr(ls, @adrs, cnt);
    IF NOT OPENTEXT(NAME,fo_bdy,TRUE) THEN BEGIN   { FOR WRITING}
      WRITELN('CAN''T OPEN FILE '+NAME);
      readln;
      EXIT;
    END;
    while ls.rem > 0 do
      writeln(fo_bdy,',"' + edgeUnpack(ls,60) + '"');
    close(fo_bdy);
  end;

  procedure ConvScrTxt(name: string; adrs: pointer; cnt: word);
  var ls: longstr; fo_bdy: text;   aline: str85;
  begin
    setLstr(ls, adrs, cnt);
    IF NOT OPENTEXT(NAME,fo_bdy,TRUE) THEN BEGIN   { FOR WRITING}
      WRITELN('CAN''T OPEN FILE '+NAME);
      readln;
      EXIT;
    END;
    while ls.rem > 0 do begin
      aline := GetLine(ls, 64);
      aline := trimRight(aline);
      writeln(fo_bdy,aline);
    end;
    close(fo_bdy);
  end;

begin
  IF PARAMCOUNT = 0 THEN BEGIN
    WRITELN('NO PARAMS');
    EXIT;
  END;
  NoExtName := SplitExt(PARAMSTR(1),fExt);
  if fExt = '' then fext := 'COM';
  FNAME := NoExtName + '.' + fExt;
  IF not READBIN(FNAME,tLS) THEN BEGIN
    WRITELN(FNAME+' NOT EXIST OR EMPTY');
    EXIT;
  END;
  bodysz := chkForBody(tls);
  IF bodysz <> 0 then writeBody(NoExtName + '.bdy',tls.cp, bodysz);
  ConvScrTxt(NoExtName + '.nf', (tls.cp+bodysz), tls.rem-bodysz);
  with tLs do
    freeMem(cp,rem);
end.