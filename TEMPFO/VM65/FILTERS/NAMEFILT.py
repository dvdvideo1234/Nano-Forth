# -*- coding: cp1251 -*-

import re

LST_FILE = "65TOKEN.LST"
ASM_FILE = "65TOKEN.ASM"
OUT_FILE = "TOKENS.TXT"

# --------------------------------------------------
# 1. Четене на символите от LST
# --------------------------------------------------

symbols = {}

# Примерен ред:
# N_ABORT : $109a           4250

lst_pattern = re.compile(
    r"^\s*((?:N_|P_)[A-Za-z0-9_?]+)\s*:\s*"
    r"\$[0-9A-Fa-f]+\s+(\d+)\s*$"
)

with open(LST_FILE, "r", encoding="cp1251") as f:
    for line in f:
        match = lst_pattern.match(line)

        if match:
            name = match.group(1)
            address = int(match.group(2))
            symbols[name] = address

print(f"Символи N_/P_ в LST: {len(symbols)}")

# --------------------------------------------------
# 2. Обработка на ASM
# --------------------------------------------------

label_pattern = re.compile(
    r"^\s*((?:N_|P_)[A-Za-z0-9_?]+)\s*:"
)

results = []
found_labels = set()

with open(ASM_FILE, "r", encoding="cp1251") as f:
    for line in f:

        # Търсим ASM етикет
        match = label_pattern.match(line)

        if not match:
            continue

        name = match.group(1)

        # Етикетът трябва да присъства в LST
        if name not in symbols:
            continue

        found_labels.add(name)

        # Разглеждаме само редове с ;
        if ";" not in line:
            continue

        # Вземаме коментара след първото ;
        comment = line.split(";", 1)[1].strip()

        # Празен коментар -> пропускане
        if not comment:
            continue

        # Първата дума от коментара
        first_token = comment.split(maxsplit=1)[0]

        # Коментарът започва с -- -> пропускане
        if first_token == "--":
            continue

        # Запис на резултата
        address = symbols[name]
        results.append(
            f"{address:5d} =: {first_token}  \\ {name}"
        )

# --------------------------------------------------
# 3. Запис на резултата
# --------------------------------------------------

with open(OUT_FILE, "w", encoding="cp1251") as f:
    for item in results:
        f.write(item + "\n")

# --------------------------------------------------
# 4. Статистика
# --------------------------------------------------

#print(f"Етикети от LST, намерени в ASM: {len(found_labels)}")
#print(f"Отпечатани редове: {len(results)}")
#print(f"Резултат: {OUT_FILE}")
#
#with open(OUT_FILE, "w", encoding="cp1251", newline="\r\n") as f:
#    for item in results:
#        f.write(item + "\n")
for item in results:
    print(item)
