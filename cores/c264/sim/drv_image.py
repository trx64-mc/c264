#!/usr/bin/env python3
"""What tb_c264_drive.v puts into the machine and into the built-in drive's memory.
  drv_image.py link OUT            the bench's own programs for both CPUs: kernal.hex (264, $C000), drvmem.hex, drvregs.hex
  drv_image.py disk ROM D64 OUT    a 1541 ROM (16 KB) and a disk image, local only: drvmem.hex (ROM and GCR tracks), drvregs.hex
drvmem.hex: bytes from the drive's RAM base on; drvregs.hex: {address[15:0], data[7:0]} for the drive's register window."""
import re, sys

BASE, TRACKS = 0x0EE0000, 0x20000       # g_ram_base, the GCR tracks behind the drive's 64 KB image
OPS = {("sei", ""): 0x78, ("cld", ""): 0xD8, ("txs", ""): 0x9A, ("nop", ""): 0xEA, ("inx", ""): 0xE8, ("dex", ""): 0xCA,
       ("lda", "#"): 0xA9, ("ldx", "#"): 0xA2, ("ldy", "#"): 0xA0, ("lda", "z"): 0xA5, ("sta", "z"): 0x85, ("ldx", "z"): 0xA6, ("bit", "z"): 0x24,
       ("inc", "z"): 0xE6, ("lda", "x"): 0xBD, ("sta", "a"): 0x8D, ("bit", "a"): 0x2C, ("jmp", "a"): 0x4C, ("dey", ""): 0x88, ("tax", ""): 0xAA, ("and", "#"): 0x29,
       ("bpl", "r"): 0x10, ("bmi", "r"): 0x30, ("bne", "r"): 0xD0}


def asm(org, text):
    lab = {}
    for final in (False, True):
        out, pc = bytearray(), org
        for line in text.splitlines():
            line = line.split(";")[0].strip()
            m = re.match(r"(\w+):\s*(.*)", line)
            if m:
                lab[m[1]] = pc
                line = m[2]
            if not line:
                continue
            op, _, arg = line.partition(" ")
            arg = arg.strip()
            def val(s): return int(s[1:], 16) if s[0] == "$" else lab.get(s, org) if s in lab or not final else lab[s]
            if not arg: b = [OPS[op, ""]]
            elif arg[0] == "#": b = [OPS[op, "#"], val(arg[1:])]
            elif op[0] == "b" and op != "bit":
                d = val(arg) - (pc + 2)
                assert not final or -128 <= d < 128 and (pc + 2) >> 8 == val(arg) >> 8, line
                b = [OPS[op, "r"], d & 255]
            elif arg.endswith(",x"): b = [OPS[op, "x"], val(arg[:-2]) & 255, val(arg[:-2]) >> 8]
            elif arg[0] == "$" and len(arg) == 3: b = [OPS[op, "z"], val(arg)]
            else: b = [OPS[op, "a"], val(arg) & 255, val(arg) >> 8]
            out += bytes(b)
            pc += len(b)
    return bytes(out)


# The computer samples 22, 29, 36 and 43 cycles after the end of the write that releases ATN; $FF13 b1 = single clock, $FF06 b4 = 0: no display, no DMA.
# The bench reads the samples off the bus as the CPU writes them.
COMPUTER = """
        sei
        cld
        ldx #$ff
        txs
        lda #$0b
        sta $ff06
        lda #$02
        sta $ff13
        lda #$0f
        sta $00
        lda #$00
        sta $01
        ldx #$00
        ldy #$08
wait:   dex
        bne wait
        dey
        bne wait
next:   lda #$04
        sta $01
ready:  bit $01
        bpl ready
        lda #$00
        sta $01
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        nop
        bit $01
        lda $01
        sta $0200
        lda $01
        sta $0201
        lda $01
        sta $0202
        lda $01
        sta $0203
        inc $10
        lda $10
        and #$1f
        tax
pause:  dex
        bne pause
        jmp next
"""
# The drive polls ATN every 7 us and writes 16, 24, 32, 40 and 48 us after the end of the read that saw it released.
DRIVE = """
        sei
        cld
        ldx #$ff
        txs
        lda #$0a
        sta $1800
        lda #$1a
        sta $1802
        ldx #$00
next:   bit $1800
        bpl next
        lda #$10
        sta $1800
poll:   bit $1800
        bmi poll
        lda $e100,x
        nop
        nop
        nop
        sta $1800
        lda $e200,x
        sta $1800
        lda $e300,x
        sta $1800
        lda $e400,x
        sta $1800
        lda #$0a
        nop
        sta $1800
        inx
        jmp next
"""


def data(i):                                    # the byte the drive sends as number i (tb_c264_drive.v has the same line)
    return (i * 167 + 13) & 255


def rom(code, extra):
    r = bytearray(b"\xff" * 0x4000)
    r[0x2000:0x2000 + len(code)] = code
    for a, b in extra.items():
        r[a - 0xC000:a - 0xC000 + len(b)] = b
    r[0x3FFA:0x4000] = bytes([0x00, 0xE0] * 3)
    return bytes(r)


def gcr(b):
    t = [10, 11, 18, 19, 14, 15, 22, 23, 9, 25, 26, 27, 13, 29, 30, 21]
    out = bytearray()
    for i in range(0, len(b), 4):
        v = 0
        for c in b[i:i + 4]:
            v = v << 10 | t[c >> 4] << 5 | t[c & 15]
        out += v.to_bytes(5, "big")
    return bytes(out)


def disk(img):
    mem, regs, pos = {}, [], 0
    ident = img[(17 * 21) * 256 + 0xA2:][:2]
    for t in range(1, 36):
        zone = 0 if t < 18 else 1 if t < 25 else 2 if t < 31 else 3
        n, size = [(21, 7692), (19, 7142), (18, 6666), (17, 6250)][zone]
        bit = 5000000 // size                   # as the app's d1541_drive.cc: 100 MHz / 20 over the bytes of a track
        trk = bytearray()
        for s in range(n):
            sec, pos = img[pos:pos + 256], pos + 256
            x = 0
            for c in sec:
                x ^= c
            h = [s, t, ident[1], ident[0]]
            trk += b"\xff" * 5 + gcr(bytes([8, h[0] ^ h[1] ^ h[2] ^ h[3]] + h + [15, 15])) + b"\x55" * 9
            trk += b"\xff" * 5 + gcr(b"\x07" + sec + bytes([x, 0, 0])) + b"\x55" * 8
        assert len(trk) <= size
        trk += b"\x55" * (size - len(trk))
        off = TRACKS + (t - 1) * 0x2000
        mem[off] = bytes(trk)
        for k, v in ((0, BASE + off), (4, (size - 1) | bit << 16)):
            for half in (0, 8):                 # the parameters go by half tracks: track t is 2(t-1); the half track after it gets the same
                for i in range(4):
                    regs.append((0x1000 + (t - 1) * 16 + half + k + i, v >> (8 * i) & 255))
    return mem, regs


def main():
    out = sys.argv[-1]
    if sys.argv[1] == "link":
        tabs = {}
        for p in range(4):                      # pair p, bit 1 on DATA ($1800 b1), bit 0 on CLK (b3); a 0 pulls the line
            pair = [data(i) >> (6 - 2 * p) & 3 for i in range(256)]
            tabs[0xE100 + p * 256] = bytes((0 if v & 2 else 2) | (0 if v & 1 else 8) for v in pair)
        open(out + "/kernal.hex", "w").write("\n".join("%02x" % c for c in rom(asm(0xE000, COMPUTER), {})) + "\n")
        mem, regs = {0xC000: rom(asm(0xE000, DRIVE), tabs)}, []
    else:
        mem, regs = disk(open(sys.argv[3], "rb").read())
        mem[0xC000] = open(sys.argv[2], "rb").read()
    regs += [(3, 1), (4, 1), (13, 0), (2, 0), (0, 1), (1, 0)]       # not write protected, disk in, 1541, device 8, power, out of reset
    with open(out + "/drvmem.hex", "w") as f:
        for a, b in sorted(mem.items()):
            f.write("@%x\n" % a + "\n".join("%02x" % c for c in b) + "\n")
    open(out + "/drvregs.hex", "w").write("\n".join("%04x%02x" % r for r in regs) + "\n")


main()
