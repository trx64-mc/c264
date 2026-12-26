"""The BASIC program of README.md (section SID card) as the bytes a Plus/4 holds at $1001, one hex byte per line, for tb_c264_boot (run_boot.sh).
Usage: python3 readme_prg.py README.md out.hex"""
import re
import sys

TOKENS = {"for": 0x81, "next": 0x82, "poke": 0x97, "to": 0xA4, "+": 0xAA, "=": 0xB2}
text = open(sys.argv[1], encoding="utf-8").read()
block = re.search(r"```\n(10 .*?)```", text, re.S).group(1)
addr, out = 0x1001, []
for line in block.strip().split("\n"):
    num, code = line.split(" ", 1)
    body = []
    while code:
        k = next((k for k in TOKENS if code.startswith(k)), "")
        body.append(TOKENS[k] if k else ord(code[0].upper()))
        code = code[len(k) or 1:]
    addr += len(body) + 5
    out += [addr & 255, addr >> 8, int(num) & 255, int(num) >> 8] + body + [0]
open(sys.argv[2], "w").write("\n".join("%02x" % b for b in out + [0, 0]) + "\n")
