# -*- coding: cp1251 -*-

import sys
import re

sys.stdin.reconfigure(encoding="cp1251")
sys.stdout.reconfigure(encoding="cp1251")

pattern = re.compile(r"^\s*(N_[A-Za-z0-9_?]+|P_[A-Za-z0-9_?]+)\s*:")

for line in sys.stdin:
    if pattern.match(line):
        print(line, end="")
