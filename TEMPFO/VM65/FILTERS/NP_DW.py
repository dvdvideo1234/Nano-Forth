# -*- coding: cp1251 -*-

import sys
import re

sys.stdin.reconfigure(encoding="cp1251")
sys.stdout.reconfigure(encoding="cp1251")

dw_pattern = re.compile(r"\bDW\b", re.IGNORECASE)
plus1_pattern = re.compile(r"\+\s*1\s*$")

for line in sys.stdin:
    # Коментарът не участва в проверката
    code = line.split(";", 1)[0]

    dw = dw_pattern.search(code)
    if not dw:
        continue

    operands = code[dw.end():]

    for operand in operands.split(","):
        operand = operand.strip()

        if not operand:
            continue

        # N_ операнд: грешка, ако завършва с +1
        if re.match(r"^N_[A-Za-z0-9_?]+", operand):
            if plus1_pattern.search(operand):
                print(line, end="")
                break

        # P_ операнд: грешка, ако завършва без +1
        elif re.match(r"^P_[A-Za-z0-9_?]+", operand):
            if not plus1_pattern.search(operand):
                print(line, end="")
                break
