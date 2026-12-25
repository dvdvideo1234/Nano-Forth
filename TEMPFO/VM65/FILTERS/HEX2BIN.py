# -*- coding: cp1251 -*-

import sys
import hashlib
from pathlib import Path


def main():
    if len(sys.argv) not in (2, 3):
        print("Usage:")
        print("  python HEX2BIN.py INPUT.HEX")
        print("  python HEX2BIN.py INPUT.HEX OUTPUT.BIN")
        return 1

    hex_file = Path(sys.argv[1])

    if not hex_file.is_file():
        print(f"ERROR: HEX file not found: {hex_file}")
        return 1

    # Изходно име по подразбиране
    if len(sys.argv) == 3:
        bin_file = Path(sys.argv[2])
    else:
        bin_file = Path.cwd() / "OUTPUTBI.BIN"

    try:
        # Прочитане на HEX файла
        hex_text = hex_file.read_text(encoding="ascii")

        # Премахване на интервали и нови редове
        hex_text = "".join(hex_text.split())

        if not hex_text:
            raise ValueError("HEX file is empty.")

        if len(hex_text) % 2 != 0:
            raise ValueError("Odd number of HEX characters.")

        # Проверка на HEX символите
        try:
            binary_data = bytes.fromhex(hex_text)
        except ValueError:
            raise ValueError("Invalid HEX characters.")

        # Запис на BIN файла
        bin_file.write_bytes(binary_data)

        # SHA-256
        sha256 = hashlib.sha256(binary_data).hexdigest().upper()

        print()
        print(f"HEX:    {hex_file.resolve()}")
        print(f"BIN:    {bin_file.resolve()}")
        print(f"SIZE:   {len(binary_data)} bytes")
        print(f"SHA256: {sha256}")

    except Exception as error:
        print(f"ERROR: {error}")
        return 1

    return 0


if __name__ == "__main__":
    sys.exit(main())

