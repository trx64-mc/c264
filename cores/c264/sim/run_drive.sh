#!/bin/sh
# #527: the C264 core with its built-in drive, both CPUs running (tb_c264_drive.v): GHDL makes Verilog of the drive and the T65, Verilator builds the bench.
# Needs ghdl, verilator and python3 (the image SIM_IMAGE of ci/images.env):  sh cores/c264/sim/run_drive.sh          the link test, PAL and NTSC
#   DLY="0 0"        c264_iec_dly's two counts, to see the test fail (default: the module's)
#   RUN="+PRG=..."   local only: real software instead, see tb_c264_drive.v
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
c=$root/cores/c264/rtl
g=$root/vendor/gideon/fpga
d=$root/cores/common/cbm_drive
out=${OUTDIR:-$here/build/drive}
mkdir -p "$out/w"
one_name() {    # GHDL names VHDL signals that differ in upper and lower case only: one declaration in Verilog, no self-assignment
  python3 - "$1" <<'PY'
import re, sys
L = open(sys.argv[1]).read().split("\n")
seen = set(); o = []
for l in L:
    if l.startswith("module "): seen = set()
    m = re.match(r"\s*wire (?:\[[^]]*\] )?(\w+);$", l)
    if m:
        if m[1] in seen: continue
        seen.add(m[1])
    m = re.match(r"\s*assign (\w+) = (\w+); // \(signal\)$", l)
    if m and m[1] == m[2]: continue
    o.append(re.sub(r"\bbreak\b", "brk_", l))
open(sys.argv[1], "w").write("\n".join(o))
PY
}
if [ ! -f "$out/drive_synth.v" ]; then
  t=$c/src/t65; b=$g/1541/vhdl_source; p=$g/6502n/vhdl_source; m=$g/ip/busses/vhdl_source
  cd "$out/w"
  ghdl synth --std=08 -fsynopsys --out=verilog "$t/T65_Pack.vhd" "$t/T65_ALU.vhd" "$t/T65_MCode.vhd" "$t/T65.vhd" -e T65 > ../t65_synth.v 2> t65.log
  one_name ../t65_synth.v
  ghdl synth --std=93c -fsynopsys -fexplicit -frelaxed-rules -Wno-hide --out=verilog "$m/endianness_pkg.vhd" "$m/mem_bus_pkg.vhd" "$m/io_bus_pkg.vhd" "$m/io_bus_splitter.vhd" \
    "$m/mem_bus_arbiter_pri.vhd" "$m/mem_to_mem32.vhd" "$g/ip/memory/vhdl_source/pseudo_dpram_8x32.vhd" "$root/cores/c264/mono/host/pseudo_dpram_8x32_x7.vhd" \
    "$g/ip/sync_fifo/vhdl_source/sync_fifo.vhd" "$g/io/sigma_delta_dac/vhdl_source/noise_generator.vhd" \
    "$p/pkg_6502_defs.vhd" "$p/pkg_6502_decode.vhd" "$p/alu.vhd" "$p/bit_cpx_cpy.vhd" "$p/implied.vhd" "$p/shifter.vhd" \
    "$p/data_oper.vhd" "$p/proc_control.vhd" "$p/proc_interrupt.vhd" "$p/proc_registers.vhd" "$p/proc_core.vhd" "$p/cpu6502.vhd" \
    "$b/c1541_pkg.vhd" "$b/via6522.vhd" "$d/tl_string_util_pkg.vhd" "$d/cia_pkg.vhd" "$d/cia_timer.vhd" "$d/cia_registers.vhd" "$d/stepper.vhd" "$d/wd177x.vhd" \
    "$d/mm_drive_cpu.vhd" "$b/c1541_timing.vhd" "$b/floppy_param_mem.vhd" "$b/floppy_mem.vhd" "$b/floppy_stream.vhd" "$b/floppy.vhd" "$b/floppy_sound.vhd" \
    "$d/drive_registers.vhd" "$d/mm_drive.vhd" "$root/cores/common/drive_mem.vhd" "$b/bin2gcr.vhd" "$b/gcr2bin.vhd" "$b/gcr_codec.vhd" "$d/cbm_drive_l2.vhd" \
    "$here/c264_drive_sim.vhd" -e c264_drive_sim > ../drive.v 2> drive.log || { grep -A2 "error" drive.log; exit 1; }
  one_name ../drive.v
  mv ../drive.v ../drive_synth.v
fi
s=$root/vendor/icepi/c64_redip_sid/reDIP-SID/gateware
cp "$s"/*.mem "$out/"
set -- $DLY
obj=obj${1:+_$1_$2}${RUN:+_view}
nice -n 15 verilator --binary --timing -O3 -CFLAGS '-O3 -march=native' -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD -j 4 --top-module tb_c264_drive ${1:+-DDLY_IN=$1 -DDLY_OUT=$2} ${RUN:+-DVIEW} \
  -Mdir "$out/$obj" --x-assign 0 --x-initial 0 -I"$s" "$s/sid_pkg.sv" "$s/../../muladd.sv" $(ls "$s"/*.sv | grep -v sid_pkg) "$c/trx/c264_sid.sv" \
  "$here/tb_c264_drive.v" "$c"/trx/c264_*.v "$root"/cores/common/sid_sockets/*.v "$root/cores/common/iec_bus.v" "$c/src/ted.v" "$c/src/colors_to_rgb.v" \
  "$out/t65_synth.v" "$out/drive_synth.v" > "$out/$obj.log" 2>&1 || { tail -30 "$out/$obj.log"; exit 1; }
[ -z "$BUILD_ONLY" ] || exit 0
cd "$out"
if [ -n "$RUN" ]; then exec nice -n 15 "$obj/Vtb_c264_drive" $RUN; fi
python3 "$here/drv_image.py" link .
nice -n 15 "$obj/Vtb_c264_drive" | tee link_pal.log
nice -n 15 "$obj/Vtb_c264_drive" +NTSC | tee link_ntsc.log
grep -q "^PASS" link_pal.log && grep -q "^PASS" link_ntsc.log
