# CLAUDE.md - rules for working on Nano-Forth

## Language

- Reply to the user in Bulgarian.

## Text encoding: CP1251

- All text files of the project are CP1251 (one byte per character, readable under Windows).
  New and edited files stay CP1251; keep CRLF line endings where the original has them.
- Python files start with `# -*- coding: cp1251 -*-` and open text files with `encoding='cp1251'`.
- Shell heredocs and most tools write UTF-8: convert such output to CP1251 before committing
  (`iconv -f utf-8 -t cp1251`), and never leave UTF-8 bytes in a file that declares cp1251.
- Characters missing from CP1251:
  - U+045D (Cyrillic i with grave, the standalone pronoun) -> U+0439 (short i). There is no
    other reading of the standalone word, so this is always the replacement.
  - arrow U+2192 -> `->`, minus sign U+2212 -> `-`; other symbols: a plain ASCII equivalent.
- This file itself is plain ASCII on purpose, so it reads the same in CP1251 and UTF-8.
- Binary files (.docx, .xlsx, .bin, .com) are not converted.

## Working with files

- Before overwriting one of the user's files, keep a copy with the suffix `.ORIG`.
- Do not write into the user's own computer folders unless asked.
- Files of ideas (such as `NVM65_IDEI.txt`) are append-only: never edit or delete existing text.

## Git

- Work in a separate branch and open a pull request; never push directly to the main branches.
- Do not rewrite published history (no force-push) unless asked.
- In sandboxed sessions GraphQL may be blocked: open pull requests with the REST API
  (`gh api repos/<owner>/<repo>/pulls -f title=... -f head=... -f base=...`).

## Checkpoints

- "CP!" (or the Bulgarian for "checkpoint") means: make a checkpoint (skill `cp`), labelled `CP_YYYY-MM-DD_HHMM`,
  with a summary .md (goal, done, decisions, files, open questions, next steps) and a copy of the working
  files. Never delete or overwrite the originals.

## This repository

- Working branch: `Threaded` (the default `master` is older). Branch from `Threaded` and target it in PRs.
- NVM65 (nibble-coded Forth VM for 6502 / Neo6502): `TEMPFO/NVM65/`.
  - Current sources: `TEMPFO/NVM65/new6502_2026-12-18/` (`N65FORTH.src`, `kernel.f`, `nibforth.py`, `nvm.py`, `XCOMP.F`).
    Build and test there: `py build.py`, `py test_vm.py` (6502 and NVM must give identical output).
  - Benchmarks: `TEMPFO/NVM65/bench/`; analysis tables: `TEMPFO/NVM65/tables/`; ISA model: `TEMPFO/NVM65/isa16/`.
  - Snapshots `TEMPFO/NVM65/_checkpoints/` and `TEMPFO/NVM65/SANDBOX/CP_*`: historical, leave them unchanged
    (including their encoding).
- Cell layout reminder: odd cell = 4 nibble ops (slot 3 executes first ... slot 0), even cell = CALL;
  ops 0, 4, 8, 12 take the rest of the cell as a field and end it; an odd op cannot sit in slot 0.
