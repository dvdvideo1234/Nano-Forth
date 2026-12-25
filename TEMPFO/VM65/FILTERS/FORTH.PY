from __future__ import annotations
from typing import Callable


class MiniForth:
    def __init__(self) -> None:
        self.stack: list[int] = []
        self.rstack: list[int] = []
        self.dict: dict[str, Callable[[], None] | list[str]] = {}
        self.compiling: bool = False
        self.current_name: str = ""
        self.current_body: list[str] = []
        self._install_builtins()

    def _pop(self) -> int:
        if not self.stack:
            raise RuntimeError("Stack underflow")
        return self.stack.pop()

    def _push(self, val: int) -> None:
        self.stack.append(int(val))

    def _install_builtins(self) -> None:
        # Аритметика (целочислена, стил Forth)
        self.dict["+"] = lambda: self._push(self._pop() + self._pop())
        self.dict["-"] = lambda: (
            lambda b, a: self._push(a - b)
        )(self._pop(), self._pop())
        self.dict["*"] = lambda: self._push(self._pop() * self._pop())
        self.dict["/"] = lambda: (
            lambda b, a: self._push(int(a / b)) if b != 0 else (_ for _ in ()).throw(ZeroDivisionError("Division by zero"))
        )(self._pop(), self._pop())
        self.dict["MOD"] = lambda: (
            lambda b, a: self._push(a % b) if b != 0 else (_ for _ in ()).throw(ZeroDivisionError("Modulo by zero"))
        )(self._pop(), self._pop())
        self.dict["/MOD"] = lambda: (
            lambda b, a: (self._push(int(a / b)), self._push(a % b))
        )(self._pop(), self._pop())
        self.dict["NEGATE"] = lambda: self._push(-self._pop())

        # Сравнения (-1 за TRUE, 0 за FALSE — стандарт за Forth)
        self.dict["="] = lambda: self._push(-1 if self._pop() == self._pop() else 0)
        self.dict["<"] = lambda: (
            lambda b, a: self._push(-1 if a < b else 0)
        )(self._pop(), self._pop())
        self.dict[">"] = lambda: (
            lambda b, a: self._push(-1 if a > b else 0)
        )(self._pop(), self._pop())
        self.dict["0="] = lambda: self._push(-1 if self._pop() == 0 else 0)

        # Побитови операции
        self.dict["AND"] = lambda: self._push(self._pop() & self._pop())
        self.dict["OR"] = lambda: self._push(self._pop() | self._pop())
        self.dict["XOR"] = lambda: self._push(self._pop() ^ self._pop())
        self.dict["INVERT"] = lambda: self._push(~self._pop())

        # Операции със стека
        self.dict["DUP"] = lambda: (
            lambda a: (self._push(a), self._push(a))
        )(self._pop())
        self.dict["DROP"] = lambda: self._pop()
        self.dict["SWAP"] = lambda: (
            lambda b, a: (self._push(b), self._push(a))
        )(self._pop(), self._pop())
        self.dict["OVER"] = lambda: (
            lambda b, a: (self._push(a), self._push(b), self._push(a))
        )(self._pop(), self._pop())
        self.dict["ROT"] = lambda: (
            lambda c, b, a: (self._push(b), self._push(c), self._push(a))
        )(self._pop(), self._pop(), self._pop())

        # Стек за връщане
        self.dict[">R"] = lambda: self.rstack.append(self._pop())
        self.dict["R>"] = lambda: self._push(self.rstack.pop() if self.rstack else (_ for _ in ()).throw(RuntimeError("Return stack underflow")))
        self.dict["R@"] = lambda: self._push(self.rstack[-1] if self.rstack else (_ for _ in ()).throw(RuntimeError("Return stack empty")))

        # Изход и диагностика
        self.dict["."] = lambda: print(self._pop(), end=" ")
        self.dict["CR"] = lambda: print()
        self.dict[".S"] = lambda: print(f"<{len(self.stack)}> " + " ".join(map(str, self.stack)))
        self.dict["WORDS"] = lambda: print(" ".join(sorted(self.dict.keys())))

    @staticmethod
    def _parse_int(token: str) -> int | None:
        try:
            if token.lower().startswith("0x"):
                return int(token, 16)
            if token.lower().startswith("0b"):
                return int(token, 2)
            return int(token, 10)
        except ValueError:
            return None

    def _exec_tokens(self, tokens: list[str]) -> None:
        i = 0
        n = len(tokens)
        while i < n:
            tok = tokens[i]

            # Коментар до края на реда при \
            if tok == "\\":
                break

            # Условен оператор: cond IF ... [ELSE ...] THEN
            if tok == "IF":
                cond = self._pop()
                depth = 1
                else_idx: int | None = None
                end_idx: int | None = None
                j = i + 1
                while j < n and depth > 0:
                    if tokens[j] == "IF":
                        depth += 1
                    elif tokens[j] == "THEN":
                        depth -= 1
                        if depth == 0:
                            end_idx = j
                            break
                    elif tokens[j] == "ELSE" and depth == 1 and else_idx is None:
                        else_idx = j
                    j += 1
                if end_idx is None:
                    raise SyntaxError("Missing THEN for IF")

                if cond != 0:
                    branch = tokens[i + 1 : else_idx if else_idx is not None else end_idx]
                else:
                    branch = tokens[else_idx + 1 : end_idx] if else_idx is not None else []
                self._exec_tokens(branch)
                i = end_idx + 1
                continue

            # Броячен цикъл: limit start DO ... LOOP
            if tok == "DO":
                depth = 1
                loop_idx: int | None = None
                j = i + 1
                while j < n and depth > 0:
                    if tokens[j] == "DO":
                        depth += 1
                    elif tokens[j] == "LOOP":
                        depth -= 1
                        if depth == 0:
                            loop_idx = j
                            break
                    j += 1
                if loop_idx is None:
                    raise SyntaxError("Missing LOOP for DO")

                start = self._pop()
                limit = self._pop()
                body = tokens[i + 1 : loop_idx]
                idx = start
                while idx < limit:
                    self.rstack.append(limit)
                    self.rstack.append(idx)
                    self._exec_tokens(body)
                    cur_idx = self.rstack.pop()
                    cur_limit = self.rstack.pop()
                    idx = cur_idx + 1
                    limit = cur_limit
                i = loop_idx + 1
                continue

            # Индекс на текущия DO ... LOOP цикъл
            if tok == "I":
                if not self.rstack:
                    raise RuntimeError("I outside DO...LOOP")
                self._push(self.rstack[-1])
                i += 1
                continue

            self._exec_single(tok)
            i += 1

    def _exec_single(self, tok: str) -> None:
        num = self._parse_int(tok)
        if num is not None:
            self._push(num)
            return

        entry = self.dict.get(tok)
        if entry is None:
            raise NameError(f"Unknown word: {tok}")
        if callable(entry):
            entry()
        else:
            self._exec_tokens(entry)

    def eval_line(self, line: str) -> None:
        raw_tokens = line.strip().split()
        i = 0
        while i < len(raw_tokens):
            tok = raw_tokens[i].upper()

            if tok == "\\":
                break

            if not self.compiling:
                if tok == ":":
                    i += 1
                    if i >= len(raw_tokens):
                        raise SyntaxError("Expected word name after ':'")
                    self.current_name = raw_tokens[i].upper()
                    self.current_body = []
                    self.compiling = True
                else:
                    self._exec_tokens([tok])
            else:
                if tok == ";":
                    self.dict[self.current_name] = list(self.current_body)
                    self.compiling = False
                    self.current_name = ""
                    self.current_body = []
                else:
                    self.current_body.append(tok)
            i += 1


def run_demo() -> None:
    forth = MiniForth()
    program = [
        "\\ Основна аритметика и стек",
        "3 4 + 2 * . CR",
        "10 20 SWAP . . CR",
        "",
        "\\ Дефиниране на нови думи",
        ": SQUARE DUP * ;",
        ": ABS DUP 0 < IF NEGATE THEN ;",
        ": SIGN DUP 0 > IF DROP 1 ELSE 0 < IF -1 ELSE 0 THEN THEN ;",
        "",
        "7 SQUARE . CR",
        "-42 ABS . CR",
        "-15 SIGN . 0 SIGN . 25 SIGN . CR",
        "",
        "\\ Цикъл от 1 до 5 (квадратите им)",
        ": SQUARES 6 1 DO I SQUARE . LOOP CR ;",
        "SQUARES",
        ".S",
    ]
    for line in program:
        if line.strip():
            forth.eval_line(line)


def repl() -> None:
    forth = MiniForth()
    print("MiniForth (Python). Напиши 'BYE' за изход, 'WORDS' за списък с думи.")
    while True:
        try:
            prompt = "... " if forth.compiling else "ok> "
            line = input(prompt)
        except (EOFError, KeyboardInterrupt):
            print()
            break
        if line.strip().upper() == "BYE":
            break
        try:
            forth.eval_line(line)
            if not forth.compiling:
                print(" ok")
        except Exception as exc:
            forth.compiling = False
            print(f" ? {exc}")


if __name__ == "__main__":
    run_demo()
    # Разкоментирай реда по-долу за интерактивен режим:
    # repl()