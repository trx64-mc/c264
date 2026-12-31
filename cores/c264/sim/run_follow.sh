#!/bin/sh
# T380: Frame follow of the C264 (Verilator, Icarus): the register (tb_c264_modereq.v), Off against the generator of before (tb_c264_same.v; it is read from git at OLD, so this needs the
# history), and the follow at full size with the C264's rates (tb_c264_follow.cpp; an hour or so of one processor). Arguments: how many follow runs, and the first of them (from 0).
set -e
here=$(cd "$(dirname "$0")" && pwd)
hd=$here/../mono/host
out=$here/build/follow
OLD=6485a78
mkdir -p "$out/old"
iverilog -g2012 -I"$hd" -o "$out/modereq.vvp" "$here/tb_c264_modereq.v" "$hd/mode_req.v"
vvp -n "$out/modereq.vvp" | tee "$out/modereq.log"
grep -q "^PASS" "$out/modereq.log"
(cd "$here" && git show $OLD:./../mono/host/hdmi_timing.v) | sed -e 's/^module hdmi_timing (/module hdmi_timing_old (/' \
  -e 's/vs <= (vc >= vs0 \&\& vc < vs1) ? vpol : ~vpol;/vs <= (hc == hs0 ? vc >= vs0 \&\& vc < vs1 : vs_on) ? vpol : ~vpol; vs_on <= (hc == hs0 ? vc >= vs0 \&\& vc < vs1 : vs_on) \&\& !do_align;/' \
  -e 's/vs <= 1.b0; cx <=/vs <= 1'\''b0; vs_on <= 1'\''b0; cx <=/' \
  -e 's/^\( *\)reg  \[11:0\] hc = 12.d0;/&\
\1reg         vs_on = 1'\''b0;/' > "$out/old/hdmi_timing_old.v"
# T390 D1 moved the vertical sync of every row to the sync pulse's start: the old generator gets the same three lines, so everything else stays compared clock by clock
(cd "$here" && git show $OLD:./../mono/host/hdmi_modes.vh) > "$out/old/hdmi_modes.vh"
build() { # <dir> <program> <top> <files...>
  d=$out/$1; p=$2; t=$3; shift 3
  nice -n 15 verilator --cc --exe --build -O3 --x-assign fast --x-initial fast --noassert -CFLAGS "-O3 -std=gnu++14" -I"$hd" -I"$out/old" --top-module "$t" -Wno-fatal -Wwarn-IMPLICIT --Mdir "$d" "$@" -o "$p" \
    > "$d.log" 2>&1 || { tail -20 "$d.log"; echo "FAIL c264 follow: build of $p"; exit 1; }
}
build same same tb_c264_same "$here/tb_c264_same.v" "$hd/hdmi_timing.v" "$out/old/hdmi_timing_old.v" "$here/tb_c264_same.cpp"
nice -n 15 "$out/same/same"
build fol follow hdmi_timing -GFOLLOW=1 "$hd/hdmi_timing.v" "$here/tb_c264_follow.cpp"
nice -n 15 "$out/fol/follow" "$@"
