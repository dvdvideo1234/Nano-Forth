# -*- coding: cp1251 -*-

import sys
import re

sys.stdin.reconfigure(encoding="cp1251")
sys.stdout.reconfigure(encoding="cp1251")

pattern = re.compile(
    r"^\s*(N_[A-Za-z0-9_?]+|P_[A-Za-z0-9_?]+)\s*:\s*"
    r"\$([0-9A-Fa-f]+)\b"
)

for line in sys.stdin:
    match = pattern.match(line)

    if match:
        address = int(match.group(2), 16)

        if address & 1:
            print(line, end="")
