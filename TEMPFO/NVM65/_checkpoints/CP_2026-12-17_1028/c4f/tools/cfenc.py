"""cfenc.py - кодира двоичен файл в ,"..." редове (по 20 байта), обратното на cfdec.py"""
import sys
def enc_byte(b):
    hi, lo = b & 0x80, b & 0x7F
    if lo < 32: s = '^' + chr(lo + 64)
    elif lo == 32: s = '_'
    elif chr(lo) in '"^_~': s = '"' + chr(lo)
    else: s = chr(lo)
    return s + ('~' if hi else '')
def enc(data, per=20):
    out = []
    for i in range(0, len(data), per):
        out.append(',"' + ''.join(enc_byte(x) for x in data[i:i+per]) + '"')
    return ('\r\n'.join(out) + '\r\n').encode('latin1')
if __name__ == '__main__':
    open(sys.argv[2], 'wb').write(enc(open(sys.argv[1], 'rb').read()))
