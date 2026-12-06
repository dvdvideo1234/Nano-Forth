#!/usr/bin/env python3
"""gen65dict.py - генератор на речника за самонастройване на V56502.

Взема:  65TOKEN.ASM   (имената са в коментара след етикета N_xxx / P_xxx)
        65TOKEN.lst   (таблицата със символи от AS65 - адресите)
Прави:  65DICT.inc    (блокът FINAL: dw размер + db "<число> =: <име> ...")
        65DICT.rpt    (отчет: кое е експортирано, кое е пропуснато, дублирани)

Употреба:
    py gen65dict.py 65TOKEN.ASM 65TOKEN.lst
    py gen65dict.py 65TOKEN.ASM 65TOKEN.lst -f moy.fth -f drugo.fth -o 65DICT.inc
    py gen65dict.py ... -r core.fth -f moy.fth      (core.fth: \\ и ( без стрипване)

Работен цикъл (FINAL е последен в кода, затова адресите не се променят):
    1) асемблирай (с празен/стар 65DICT.inc)  ->  65TOKEN.lst
    2) py gen65dict.py ...                    ->  65DICT.inc
    3) асемблирай пак                         ->  65TOKEN.bin

Правило за име: първата дума от коментара след етикета (N_/P_ в колона 0).
Пропуска се: няма коментар; първата дума е нелатинска (описание на български);
"(" или "--..." (стек-коментар); "(GET"/"(SET"/"(GET/SET" (описание на метод).
Може да се поправи с -c names.cfg:
    N_PARSE = PARSE          ; принудително име
    N_NUMBASE = BASE
    N_FOO =                  ; принудително пропускане
    immediate N_FOO          ; добавя и име с бектик (immediate)
    noimmediate N_FOO        ; маха immediate (по подразбиране няма такива)
Токен: N_ -> адресът; P_ -> адресът+1 (нечетен = примитив). Десетично.
"""
import argparse
import re
import sys

DICT_TOP = 0x8000
HELPER = "DP!"                 # помощна дума за преместване на DP (само ако има .fth)
STOP_WORDS = {"PRIMITIVE", "C"}
# Непосредствени (immediate) думи: в режим компилация FINDC търси име + "`" (бектик),
# затова за тях в речника влиза и втори запис с бектик. По подразбиране:
DEFAULT_IMMEDIATE = set()      # имената с бектик се пишат директно в коментара (напр. ;` и ,<`)


def read_latin1(path):
    return open(path, "rb").read().decode("latin-1")


def parse_lst(path):
    sym = {}
    for line in read_latin1(path).replace("\r", "").split("\n"):
        m = re.match(r"^\s*(\S+) : \$([0-9a-fA-F]+)\s+\d+\s*$", line)
        if m:
            sym[m.group(1)] = int(m.group(2), 16)
    return sym


LABEL_RE = re.compile(r"^((?:N|P)_[^\s:;]*)\s*:?(.*)$")


def parse_labels(asm_text):
    out = []
    for ln, line in enumerate(asm_text.replace("\r", "").split("\n"), 1):
        m = LABEL_RE.match(line)
        if not m:
            continue
        rest = m.group(2)
        comment = rest.split(";", 1)[1].strip() if ";" in rest else ""
        out.append((ln, m.group(1), comment))
    return out


def name_from_comment(comment):
    if not comment:
        return None, "няма коментар"
    parts = comment.split()
    tok = parts[0]
    if any(ord(c) > 127 for c in tok):
        return None, "описание (не-ASCII)"
    if tok == "(" and len(parts) == 1:
        return "(", ""                      # самата дума ( - коментарът е само "("
    if tok == "(" or tok.startswith("--"):
        return None, "стек-коментар"
    if tok in ("(GET", "(SET", "(GET/SET"):
        return None, "описание на метод"
    if tok in STOP_WORDS:
        return None, "бележка, не име"
    if len(tok) > 252:
        return None, "име > 252"
    return tok, ""


def parse_cfg(path):
    cfg, imm_add, imm_del = {}, set(), set()
    if not path:
        return cfg, imm_add, imm_del
    for line in read_latin1(path).replace("\r", "").split("\n"):
        line = line.split(";", 1)[0].strip()
        if not line:
            continue
        m = re.match(r"^(immediate|noimmediate)\s+(\S+)$", line, re.I)
        if m:
            (imm_add if m.group(1).lower() == "immediate" else imm_del).add(m.group(2))
            continue
        m = re.match(r"^(\S+)\s*=\s*(\S*)$", line)
        if m:
            cfg[m.group(1)] = m.group(2)
    return cfg, imm_add, imm_del


def forth_text(path, strip=True):
    raw = read_latin1(path).replace("\r", "")
    if not strip:
        return " ".join(raw.split())
    out = []
    in_par = False                          # ( коментар ) може да е на няколко реда
    for line in raw.split("\n"):
        for t in line.split():
            if in_par:
                if t.endswith(")"):
                    in_par = False
                continue
            if t == "\\":
                break                       # \ коментар до края на реда
            if t == "(":
                in_par = True
                continue
            out.append(t)
    return " ".join(out)


def token_of(label, sym):
    addr = sym[label]
    if addr & 1:
        raise ValueError("%s е на нечетен адрес $%04X" % (label, addr))
    return addr + 1 if label.startswith("P_") else addr


def db_lines(text, width=48):
    """db редове; ", ; и \\ (и непечатими) отиват като числа - безопасно за AS65."""
    lines = []
    for i in range(0, len(text), width):
        chunk = text[i:i + width]
        items, cur = [], ""
        for ch in chunk:
            if 32 <= ord(ch) < 127 and ch not in '";\\':
                cur += ch
            else:
                if cur:
                    items.append('"%s"' % cur)
                    cur = ""
                items.append(str(ord(ch)))
        if cur:
            items.append('"%s"' % cur)
        lines.append("    db  " + ",".join(items))
    return lines


def main():
    ap = argparse.ArgumentParser(description="Речник за самонастройване на V56502")
    ap.add_argument("asm")
    ap.add_argument("lst")
    ap.add_argument("-f", "--forth", action="append", default=[],
                    help="файл с Форт текст (може няколко пъти)")
    ap.add_argument("-r", "--raw", action="append", default=[],
                    help="файл, добавян ПРЕДИ -f и без махане на коментари "
                         "(за дефинициите на \\ и ( ; без коментари вътре)")
    ap.add_argument("-c", "--cfg", help="names.cfg - ръчни поправки на имената")
    ap.add_argument("-o", "--out", default="65DICT.inc")
    ap.add_argument("--label-names", action="store_true",
                    help="пропуснатите се експортират с име от етикета (без N_/P_)")
    ap.add_argument("--no-strip", action="store_true",
                    help="не махай \\ и ( ) коментари от .fth")
    ap.add_argument("--allow-dups", action="store_true",
                    help="не спирай при дублирани имена (P_ бие N_, иначе печели по-късният)")
    ap.add_argument("--dp", action="store_true",
                    help="премести DP след текста и без .fth файл")
    a = ap.parse_args()

    sym = parse_lst(a.lst)
    labels = parse_labels(read_latin1(a.asm))
    cfg, imm_add, imm_del = parse_cfg(a.cfg)
    for need in ("FINAL", "_END_CODE", "N_TODP"):
        if need not in sym:
            sys.exit("липсва символ %s в %s" % (need, a.lst))

    # проверка за подравняване: всички нишки/примитиви трябва да са на ЧЕТНИ адреси
    odd = sorted((v, k) for k, v in sym.items()
                 if (k.startswith("N_") or k.startswith("P_")) and v & 1)
    if odd:
        print("ГРЕШКА: N_/P_ етикети на НЕЧЕТНИ адреси (токените им ще са грешни):")
        for v, k in odd:
            print("   %-14s $%04X" % (k, v))
        print("Най-често: db с нечетна дължина (напр. низ без байт за дължина) преди тях.")
        sys.exit(2)

    chosen, skipped, problems = [], [], []
    for ln, label, comment in labels:
        if label not in sym:
            problems.append("ред %d: %s не е в .lst (локален/премахнат?)" % (ln, label))
            continue
        if label in cfg:
            if cfg[label] == "":
                skipped.append((label, "ръчно пропуснат"))
                continue
            name, why = cfg[label], ""
        else:
            name, why = name_from_comment(comment)
            if name is None and a.label_names:
                name, why = label[2:], ""
        if name is None:
            skipped.append((label, why))
            continue
        chosen.append((ln, label, name))

    # дублирани имена: P_ бие N_; иначе печели по-късният в файла
    best = {}
    dups = []
    for ln, label, name in chosen:
        if name in best:
            old = best[name]
            keep_new = not (old[1].startswith("P_") and label.startswith("N_"))
            dups.append((name, old[1], label, label if keep_new else old[1]))
            if keep_new:
                best[name] = (ln, label)
        else:
            best[name] = (ln, label)
    if dups and not a.allow_dups:
        print("ГРЕШКА: дублирани имена (%d) - дай им различни имена в коментарите:" % len(dups))
        for name, l1, l2, _ in dups:
            print("   %-10s %s / %s" % (name, l1, l2))
        print("(или пусни с --allow-dups: P_ бие N_, иначе печели по-късният)")
        sys.exit(3)
    entries = []
    for ln, label, name in chosen:
        if best.get(name, (None, None))[1] == label and name != "=:":
            entries.append((label, name, token_of(label, sym)))

    imm = (DEFAULT_IMMEDIATE | imm_add) - imm_del
    for label, name, tok in list(entries):
        if label in imm:
            entries.append((label, name + "`", tok))      # immediate = име + бектик

    final = sym["FINAL"]
    parts_txt = [forth_text(p, False) for p in a.raw] + \
                [forth_text(p, not a.no_strip) for p in a.forth]
    ftext = " ".join(parts_txt).strip()
    use_dp = bool(ftext) or a.dp

    def build(freemem):
        parts = ["%d =: %s" % (tok, name) for _, name, tok in entries]
        if use_dp:
            have = [n for _, n, t in entries if t == token_of("N_TODP", sym)]
            hname = have[0] if have else HELPER
            if not have:
                parts.append("%d =: %s" % (token_of("N_TODP", sym), hname))
            parts.append("%d %s" % (freemem, hname))
        if ftext:
            parts.append(ftext)
        return " ".join(parts)

    free = final + 2
    for _ in range(8):                      # fixpoint: FREEMEM зависи от дължината
        text = build(free)
        if (final + 2 + len(text)) & 1:     # DP трябва да е ЧЕТЕН (нишките са на четни адреси)
            text += " "
        new_free = final + 2 + len(text)
        if new_free == free:
            break
        free = new_free
    else:
        sys.exit("FREEMEM не се установява")

    with open(a.out, "w", encoding="ascii", newline="\r\n") as f:
        f.write("; GENERATED by gen65dict.py - do not edit by hand\n")
        f.write("; entries=%d  text=%d bytes  forth=%s\n" % (
            len(entries), len(text), ",".join(a.forth) or "-"))
        f.write("FINAL:\n")
        f.write("    dw  FREEMEM-FINAL-2          ; text size\n")
        f.write("\n".join(db_lines(text)) + "\n")
        f.write("FREEMEM:\n")

    dict_bytes = 6 + sum(len(n) + 3 for _, n, _ in entries) \
        + (len(HELPER) + 3 if use_dp and not any(t == token_of("N_TODP", sym) for _, _, t in entries) else 0)
    # (=: записът от _END_CODE = 6 байта, включва и нулата накрая)
    code_start = free if use_dp else sym["_END_CODE"]
    rpt = []
    rpt.append("== ЕКСПОРТИРАНИ (%d) ==" % len(entries))
    for label, name, tok in entries:
        rpt.append("%-14s %-12s токен %5d ($%04X)%s" % (
            name, label, tok, tok, "   (immediate)" if name.endswith("`") else ""))
    rpt.append("\n== ПРОПУСНАТИ (%d) ==" % len(skipped))
    for label, why in skipped:
        rpt.append("%-16s %s" % (label, why))
    rpt.append("\n== ДУБЛИРАНИ ИМЕНА (%d) ==" % len(dups))
    for name, l1, l2, win in dups:
        rpt.append("%-10s %s / %s  -> %s" % (name, l1, l2, win))
    if problems:
        rpt.append("\n== ПРОБЛЕМИ ==")
        rpt.extend(problems)
    rpt.append("\n== ПАМЕТ ==")
    rpt.append("FINAL=$%04X  FREEMEM=$%04X  текст=%d B" % (final, free, len(text)))
    rpt.append("речникът заема ~%d B (от $%04X надолу до $%04X)" % (
        dict_bytes, DICT_TOP, DICT_TOP - dict_bytes))
    rpt.append("свободно за код: $%04X..$%04X = %d B" % (
        code_start, DICT_TOP - dict_bytes, DICT_TOP - dict_bytes - code_start))
    report = "\n".join(rpt) + "\n"
    rpt_path = re.sub(r"\.[^.]*$", "", a.out) + ".rpt"
    open(rpt_path, "w", encoding="utf-8").write(report)
    print(report)
    print("записани: %s, %s" % (a.out, rpt_path))


if __name__ == "__main__":
    main()
