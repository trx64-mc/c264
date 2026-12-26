#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The benches of the SID sockets (Icarus Verilog, a minute): sh cores/common/sid_sockets/sim/run.sh [build dir]
set -e
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-$here/../../../../build/sid_sockets_sim}
mkdir -p "$out"
iverilog -g2012 -Wimplicit -o "$out/bus.vvp" "$here/tb_sid_sockets.v" "$here/sock_chip.v" "$here/../sid_sockets.v"
iverilog -g2012 -Wimplicit -o "$out/audio.vvp" "$here/tb_sid_sock_audio.v" "$here/../sid_sock_audio.v"
nice -n 15 vvp -n "$out/bus.vvp" | tee "$out/bus.log"
nice -n 15 vvp -n "$out/audio.vvp" | tee "$out/audio.log"
grep -q "^PASS tb_sid_sockets" "$out/bus.log" && grep -q "^PASS tb_sid_sock_audio" "$out/audio.log" && ! grep -q "^FAIL" "$out/bus.log" "$out/audio.log"
