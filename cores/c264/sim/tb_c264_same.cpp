// T380: drives tb_c264_same.v, see there.
#include "Vtb_c264_same.h"
#include "verilated.h"
#include <cstdio>
int main()
{
    int fails = 0;
    for (int row : { 0, 1, 2, 6, 7, 8, 9, 10, 11 }) {
        Vtb_c264_same d;
        long n = 0, bad = 0; int frames = 0, pcy = 0;
        auto clk = [&] { d.clk = 0; d.eval(); d.clk = 1; d.eval(); n++; if (n % 400000 == 0) d.tgl = !d.tgl; };
        d.mode = row; d.align = 0; d.tgl = 0; d.rst = 1;
        for (int i = 0; i < 20; i++) clk();
        d.rst = 0;
        bool ran = false, cut = false;
        while (frames < 3 && n < 12000000) {
            clk();
            bad += d.bad; ran |= d.run;
            d.align = frames == 1 && !cut && d.cy == 300 && d.cx == 500;     // one pulse; a locked row (1080p) restarts at the active area
            cut |= d.align;
            if (d.cy == 0 && pcy) frames++;
            pcy = d.cy;
        }
        printf("row %2d: %ld clocks, %d frames, %ld differ\n", row, n, frames, bad);
        if (!ran || frames < 3 || bad) fails++;
    }
    printf(fails ? "FAIL c264 follow off: %d rows\n" : "PASS c264 follow off: the timing of before in 9 rows\n", fails);
    return fails != 0;
}
