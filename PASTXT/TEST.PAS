program TEST; {generate text from com file}

USES FILIB, CRT;

  VAR
      FNAME: STRING;


begin

  REPEAT
    WRITELN;
    REPEAT FNAME := READKEY;
      WRITE(FNAME[1],' ',BYTE(FNAME[1]))
    UNTIL FNAME = ^A;

    WRITELN;
    FNAME := EXPECT;
  UNTIL FNAME = 'END' ;

end.