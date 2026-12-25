
#!/usr/bin/env python3
import sys
from pathlib import Path

src = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("65TOKEN.bin")
dst = Path(sys.argv[2]) if len(sys.argv) > 2 else src.with_suffix(".hex")

data = src.read_bytes()

with dst.open("w", encoding="ascii", newline="\n") as f:
    for i in range(0, len(data), 16):
        f.write(data[i:i+16].hex().upper() + "\n")

print(f"{src} -> {dst}")
print(f"SIZE: {len(data)} bytes")
