#!/bin/sh
# T369: the SID card in the whole C264 core (c264_core with the real TED, T65 and reDIP-SID) under Verilator: a small 6502 program of this bench does the register
# writes and reads on the machine's bus; 2.7 s of machine time, about half an hour. TB=tb_c264_sock: a real SID in
# the board's sockets instead, with chip models, a few minutes. TB=tb_c264_tape: the datasette's READ and SENSE pins at $01 and $FD10 (#527), a minute. No ROM image is needed. Runs in the simulation image of ci/images.env (GHDL, Verilator): sh cores/c264/sim/run_sid.sh [build dir]
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
c=$root/cores/c264/rtl
s=$root/vendor/icepi/c64_redip_sid
g=$s/reDIP-SID/gateware
tb=${TB:-tb_c264_sid}
out=${1:-$here/build/$tb}
mkdir -p "$out"
out=$(cd "$out" && pwd)
t=$c/src/t65
(cd "$out" && ghdl synth --std=08 -fsynopsys --out=verilog $t/T65_Pack.vhd $t/T65_ALU.vhd $t/T65_MCode.vhd $t/T65.vhd -e T65 > t65_raw.v 2> t65.log)
python3 - "$out/t65_raw.v" "$out/t65_synth.v" <<'PY'
import re, sys
# GHDL names the VHDL signals ALU_Q and alu_q (one name in Verilog): one declaration, no self-assignment; "break" is a SystemVerilog keyword
seen, o = False, []
for l in re.sub(r"\bbreak\b", "brk_", open(sys.argv[1]).read()).split("\n"):
    if l.strip() == "wire [7:0] alu_q;":
        if seen:
            continue
        seen = True
    if l.strip() != "assign alu_q = alu_q; // (signal)":
        o.append(l)
open(sys.argv[2], "w").write("\n".join(o))
PY
cp "$g"/*.mem "$out/"
verilator --binary --timing -O3 -CFLAGS -O3 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -j 4 --top-module $tb --Mdir "$out/obj" --x-assign 0 --x-initial 0 -I"$g" \
  "$g/sid_pkg.sv" "$s/muladd.sv" "$g/sid_control.sv" "$g/sid_core.sv" "$g/sid_dac.sv" "$g/sid_envelope.sv" "$g/sid_filter.sv" "$g/sid_voice.sv" "$g/sid_waveform.sv" \
  "$c/trx/c264_sid.sv" "$here/$tb.v" "$root"/cores/common/sid_sockets/*.v "$root"/cores/common/sid_sockets/sim/sock_chip.v "$c"/trx/c264_*.v "$c/src/ted.v" "$c/src/colors_to_rgb.v" "$out/t65_synth.v" > "$out/verilator.log" 2>&1 \
  || { tail -40 "$out/verilator.log"; echo "FAIL build"; exit 1; }
cd "$out" && nice -n 15 stdbuf -oL "obj/V$tb" | tee sid.log
grep -q "^PASS $tb" sid.log
