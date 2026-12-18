import sys,re
def dec_str(s):
    out=bytearray(); i=0
    while i<len(s):
        c=s[i]
        if c=='^': b=ord(s[i+1])-64; i+=2
        elif c=='"': b=ord(s[i+1]); i+=2      # "_ -> _, "" -> "
        elif c=='_': b=32; i+=1
        else: b=ord(c); i+=1
        if i<len(s) and s[i]=='~': b|=0x80; i+=1
        out.append(b&255)
    return bytes(out)
def dec_file(p):
    t=open(p,'rb').read().decode('latin1')
    out=bytearray()
    for line in t.splitlines():
        m=re.search(r',"(.*)"\s*$',line)
        if m: out+=dec_str(m.group(1))
    return bytes(out)
if __name__=='__main__':
    b=dec_file(sys.argv[1]); print(len(b)); open(sys.argv[2],'wb').write(b)
