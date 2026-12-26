#!/bin/sh
# T90 S7: the TED's register writes to audio samples (tb_c264_tedsnd).
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
c=$root/cores/c264/rtl
out=$here/build
mkdir -p "$out"
src="$here/tb_c264_tedsnd.v $c/trx/c264_nco.v $c/trx/c264_audio.v $c/src/ted.v"
iverilog -g2012 -o "$out/tedsnd.vvp" $src
cd "$out"
nice -n 15 vvp -n tedsnd.vvp | tee tedsnd.log
grep -q "^PASS tb_c264_tedsnd" tedsnd.log
echo "PASS tedsnd"
