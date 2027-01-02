// T380 bench: Frame follow of mono/host/hdmi_timing.v at full size with the rates of the Commodore 264 (Verilator); trx64-mc/amiga's tb_follow.cpp (T370) with this core's runs. A model of
// the core gives its frame ends (jitter; PAL 312 lines, NTSC 262 lines, a pause as for the menu); a model of the application shows a frame 0.3 .. 6 ms after its end at the next output frame. The
// scaler's one align pulse of the 1080p rows comes early in the first frame, as in hdmi_out.v. Checked on every output frame: the number of lines is the row's (but in the long frame of a
// jump), the vertical sync changes only where the sync pulse starts (T390 D1), its lines differ by at most one pixel, sync pulse, back porch and active area are the row's; and per phase, once locked: the frame's length holds within a few pixels, no core frame is
// shown twice or not at all (counted and printed for a phase that does not follow as well, where it is what the rates make of it). A followed row's sync pulse begins at cx 4 (where the data island's preamble begins) and its front porch is 8 pixels or more.
// The steps: a phase without a long frame of its own (longs 0) is checked from its first frame on, the settling included: no line longer or shorter by more than one pixel than in the frame
// before, the frame's length by at most 1/8 pixel a line, by at most 2 pixels a line within 16 frames. The last two runs before Off are for a program that
// changes the TED's lines: 312 to 311 lines and back, missing and late events, disturbed frames, the core standing and coming back with the worst phase.
// One line per phase; PASS at the end.
#include "Vhdmi_timing.h"
#include "verilated.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <algorithm>
static int fails;
static void bad(const char *w, double got, double want) { if (fails++ < 20) printf("FAIL %s: %g, want %g\n", w, got, want); }
struct Phase { const char *name; double lines_a, lines_b, line_ck; int frames, settle; bool in; bool still; int longs; int once; int kind; };   // the core's fields in lines, taking turns; its line in ticks of the PAL clock; output frames, those before the checks (all of them: no check of the rate); followed; the core stands; long frames it may make; every frame shown once from this output frame on (-1: from settle on); what disturbs it (enum Kind)
enum Kind { NONE, MISSING, LATE, BURST, DISTURBED, WORST };   // one event in 32 does not come; three events 0.5 ms late; 20 frames of 311 lines; six frames of other lengths; the first event at the worst phase
struct Run { int row; int fol; int vtot, hs, hbp, hact, vact, gear; double pix; Phase ph[7]; };
static double rnd() { return rand() / (RAND_MAX + 1.0); }
static const double TICK = 50e6 * 56.75 / 90 * 0.9;                 // c264_nco's PAL clock: sys_clk x 9 / 10 = 28.375 MHz
static void run(const Run &r)
{
    Vhdmi_timing d;
    auto clk = [&] { d.clk = 0; d.eval(); d.clk = 1; d.eval(); };
    d.mode = r.row; d.fol = r.fol; d.align = 0; d.rst = 1; d.core_tgl = 0;
    for (int i = 0; i < 20; i++) clk();
    d.rst = 0;
    const double clkhz = r.pix * r.gear;
    double now = 0, ev = 5000, evj = 5000; long core = 0, shown = 0, avail_n = 0; bool fa = false;
    double avail_t = 0; long pend = 0;
    int pcy = -1; bool php = false, pde = false; long x = 0, lmin = 1 << 30, lmax = 0, flen = 0; int lines = 0, act = 0, hsw = 0, bp = 0, dew = 0, fp = 0, at = -1, fpmin = 1 << 30; bool pvs = false;
    bool started = false;
    unsigned jumps = 0;
    long pmin = 0, pmax = 0, prev = 0, hist[16] = {0}; int seen = 0;     // the line and the length of the frame before, of the last 16; whole frames since the last long one
    double tnom = 0;                                                    // the core's frame in clocks
    const double align_at = r.row == 14 || r.row == 8 || r.row == 2 ? 1e6 : -1;   // hm_locked rows: vic_scaler's align
    for (const Phase &p : r.ph) {
        if (!p.name) break;
        long rep = 0, drop = 0, lo = 1L << 40, hi = 0, n = 0; double sum = 0; int changed = 0; long last = 0, biggest = 0, lstep = 0, fstep = 0, slope = 0, lastrep = -1, rateat = -1, phat = -1, k = 0; const unsigned jumps0 = jumps;
        const int once = p.once < 0 ? p.settle : p.once;
        if (!p.still) tnom = (p.lines_a + p.lines_b) / 2 * p.line_ck / TICK * clkhz;
        if (!p.still && ev < now) { ev = now + (p.kind == WORST ? 0.85 * tnom : 1000); evj = ev; }
        while (n < p.frames) {
            if (!p.still && now >= evj) {
                if (!(p.kind == MISSING && k % 32 == 20)) d.core_tgl = !d.core_tgl;
                core++; k++;
                avail_n = core; avail_t = now + (0.0003 + 0.0057 * rnd()) * clkhz;
                fa = !fa;
                double li = fa ? p.lines_a : p.lines_b;
                static const double odd[6] = { 100, 312, 40, 400, 312, 200 };
                if (p.kind == BURST && k >= 40 && k < 60) li = 311;
                if (p.kind == DISTURBED && k >= 40 && k < 46) li = odd[k - 40];
                ev += li * p.line_ck / TICK * clkhz; evj = ev + rnd() * 20e-6 * clkhz;
                if (p.kind == LATE && k % 40 < 3) evj += 0.0005 * clkhz;
            }
            if (avail_n && now >= avail_t) { pend = avail_n; avail_n = 0; }
            const bool ce = d.ce;                                   // the pixel registers change at this edge
            d.align = now == align_at;
            clk(); now++;
            if (d.align) { started = false; seen = 0; x = 0; pcy = -1; }      // the frame was cut on purpose
            if (!ce || !d.running) continue;
            if (d.cx == 0) {                                        // a line has started: the one before is whole
                if (started && x) {
                    lines++; flen += x; lmin = std::min(lmin, x); lmax = std::max(lmax, x);
                    if (hsw != r.hs) bad("sync pulse", hsw, r.hs);
                    if (dew && (dew != r.hact || bp != r.hbp)) bad("active pixels / back porch", dew * 10000.0 + bp, r.hact * 10000.0 + r.hbp);
                    if (r.fol && (at != 4 || fp < 8)) bad("sync pulse at cx / front porch", at * 10000.0 + fp, 40008);
                    fpmin = std::min(fpmin, fp);
                    if (dew) act++;
                }
                x = 0; hsw = bp = dew = 0;
                if (d.cy == 0 && pcy != 0) {
                    if (started && lines) {
                        const unsigned j = d.fol_st >> 16;
                        n++; sum += flen;
                        if (lines != r.vtot && j == jumps && lines < r.vtot) bad("lines", lines, r.vtot);
                        if (lines > r.vtot) { if (n > p.settle) bad("a long frame after the settling", lines, r.vtot); }
                        if (lmax - lmin > 1) bad("lines of one frame differ by", lmax - lmin, 1);
                        if (act != r.vact) bad("active lines", act, r.vact);
                        if (j != jumps || lines != r.vtot) seen = 0;
                        else {
                            if (seen && (p.longs == 0 || j == jumps0 + p.longs) && p.in) {
                                lstep = std::max(lstep, std::max(labs(lmax - pmax), labs(lmin - pmin))); fstep = std::max(fstep, labs(flen - prev));
                                if (seen >= 16) slope = std::max(slope, labs(flen - hist[n % 16]));
                            }
                            hist[n % 16] = flen; seen++;
                        }
                        pmin = lmin; pmax = lmax; prev = flen;
                        if (p.in && !p.still) {
                            if (fabs(flen * r.gear / tnom - 1) > 100e-6) rateat = n;                 // the rate, the phase correction in it, is not yet there
                            double e = (now - ev) / tnom - 21.0 / 32; e -= floor(e + 0.5);
                            if (fabs(e) > 1.0 / 32) phat = n;
                        }
                        jumps = j;
                        if (last && lines == r.vtot && labs(flen - last) > biggest) biggest = labs(flen - last);
                        if (n > p.settle) { lo = std::min(lo, flen); hi = std::max(hi, flen); changed += flen != last; }
                        last = lines == r.vtot ? flen : 0;
                    }
                    if (started && !p.still && n > 1 && pend != shown + 1) { lastrep = n; if (n > once) { if (pend == shown) rep++; else if (pend > shown + 1) drop += pend - shown - 1; } }
                    shown = pend;
                    started = true; lines = 0; act = 0; flen = 0; lmin = 1 << 30; lmax = 0;
                }
                pcy = d.cy;
            }
            const bool hp = d.hs == (r.row == 12 || r.row == 6 || r.row == 10 || r.row == 0 ? 0 : 1);
            if (started && at >= 0 && (bool)d.vs != pvs && !(hp && !hsw)) bad("the vertical sync changes away from the sync pulse's start, at cx", d.cx, at);   // T390 D1; from the first sync pulse on: before it pvs is not the idle level of a row with negative syncs
            pvs = d.vs;
            if (hp && !hsw) { at = d.cx; fp = x; }
            if (hp) hsw++; else if (hsw && !d.de && !dew) bp++;
            if (d.de) dew++;
            x++;
        }
        const unsigned st = d.fol_st;
        if (p.settle >= p.frames) lo = hi = last;                   // no frames behind the settling: the last one is printed
        const double mean = r.pix / ((double)(lo + hi) / 2), want = p.still ? 0 : TICK / (p.line_ck * (p.lines_a + p.lines_b) / 2);
        printf("row %2d %-26s core %7.4f Hz out %7.4f Hz | line %u + 0..1 x %d lines | frame %ld..%ld px, changed in %d of %d, biggest step %ld | shown twice %ld, not shown %ld | long frames so far %u, vic %d | sync at cx %d, shortest front porch %d\n",
               r.row, p.name, want, mean, st & 4095, r.vtot, lo, hi, changed, p.frames - p.settle, biggest, rep, drop, st >> 16, d.vic, at, fpmin); fpmin = 1 << 30;
        printf("       steps: line %ld px, frame %ld px, in 16 frames %ld px | long frames %u | last frame shown twice or left out: %ld, rate within 100 ppm after %ld, phase within 1/32 after %ld\n", lstep, fstep, slope, jumps - jumps0, lastrep, rateat, phat);
        if ((int)(jumps - jumps0) != p.longs) bad("long frames of the phase", jumps - jumps0, p.longs);
        if (lstep > 1) bad("a line's length changes from frame to frame by", lstep, 1);
        if (fstep > r.vtot / 8) bad("the frame's length changes from frame to frame by", fstep, r.vtot / 8);
        if (slope > 2 * r.vtot) bad("the frame's length changes in 16 frames by", slope, 2 * r.vtot);
        if (((st >> 12) & 1) != p.in) bad("line length in use", (st >> 12) & 1, p.in);
        if (p.in && !p.still) {
            if (rep || drop) bad("shown twice / not shown", rep + drop, 0);
            if (p.settle < p.frames && fabs(mean / want - 1) > 20e-6) bad("rate, ppm off", (mean / want - 1) * 1e6, 0);
        }
        if (p.settle < p.frames && hi - lo > (p.in ? 400 : 0)) bad("the frame's length moves by", hi - lo, p.in ? 400 : 0);
    }
}
int main(int argc, char **argv)      // arguments: how many runs, and the first of them (from 0): the six side by side take a sixth of the time
{
    // the TED's line: 57 x 8 dots of 4 clocks (ted.v; run_std.sh: 632320 sys_clk a PAL frame of 312 lines = 49.861 Hz); NTSC 262 lines at sys_clk x 2268 / 2497 = 59.923 Hz
    const double P = 1824, N = 1824 * (9. / 10) / (2268. / 2497);
    const Run runs[] = {
        { 14, 1, 1125, 44, 148, 1920, 1080, 1, 148085621, { { "PAL", 312, 312, P, 1500, 1200, true, false, 1, -1, NONE }, { "menu: core stands", 1, 1, P, 150, 10, true, true, 0, -1, NONE }, { "PAL after the menu", 312, 312, P, 1800, 1500, true, false, 0, -1, NONE } } },
        { 14, 1, 1125, 44, 148, 1920, 1080, 1, 148085621, { { "NTSC", 262, 262, N, 1500, 1200, true, false, 1, -1, NONE }, { "PAL after NTSC", 312, 312, P, 1800, 1500, true, false, 1, -1, NONE } } },
        { 13, 1, 750, 40, 220, 1280, 720, 2, 74042811, { { "PAL", 312, 312, P, 1500, 1200, true, false, 1, -1, NONE }, { "NTSC after PAL", 262, 262, N, 1800, 1500, true, false, 1, -1, NONE } } },
        { 8, 1, 1125, 44, 148, 1920, 1080, 1, 148071211, { { "NTSC", 262, 262, N, 1500, 1200, true, false, 1, -1, NONE }, { "PAL on a 60 Hz row", 312, 312, P, 500, 300, false, false, 0, -1, NONE } } },
        { 7, 1, 750, 40, 220, 1280, 720, 2, 74035605, { { "NTSC", 262, 262, N, 1500, 1200, true, false, 1, -1, NONE } } },
        { 12, 1, 625, 64, 68, 720, 576, 5, 26924658, { { "PAL", 312, 312, P, 1500, 1200, true, false, 1, -1, NONE } } },
        { 6, 1, 525, 96, 48, 640, 480, 5, 25125345, { { "NTSC", 262, 262, N, 1500, 1200, true, false, 1, -1, NONE } } },
        { 9, 1, 650, 124, 88, 800, 600, 3, 41051794, { { "NTSC", 262, 262, N, 1500, 1200, true, false, 1, -1, NONE } } },
        { 10, 1, 806, 136, 160, 1024, 768, 2, 64995343, { { "NTSC", 262, 262, N, 1500, 1200, true, false, 1, -1, NONE } } },
        { 11, 1, 1052, 112, 248, 1280, 1024, 1, 106548910, { { "NTSC", 262, 262, N, 1500, 1200, true, false, 1, -1, NONE } } },
        { 14, 1, 1125, 44, 148, 1920, 1080, 1, 148085621, { { "PAL", 312, 312, P, 1000, 850, true, false, 1, -1, NONE }, { "one event of 32 missing", 312, 312, P, 1000, 850, true, false, 0, 0, MISSING },
              { "events 0.5 ms late", 312, 312, P, 200, 200, true, false, 0, 0, LATE }, { "20 frames of 311", 312, 312, P, 300, 300, true, false, 0, 0, BURST },
              { "312 -> 311", 311, 311, P, 1200, 1100, true, false, 0, 0, NONE }, { "311 -> 312", 312, 312, P, 1200, 1100, true, false, 0, 0, NONE } } },
        { 14, 1, 1125, 44, 148, 1920, 1080, 1, 148085621, { { "PAL", 312, 312, P, 1000, 850, true, false, 1, -1, NONE }, { "six disturbed frames", 312, 312, P, 900, 900, true, false, 0, 500, DISTURBED },
              { "core stands", 1, 1, P, 100, 10, true, true, 0, -1, NONE }, { "comes back, worst phase", 312, 312, P, 1700, 1600, true, false, 0, 500, WORST } } },
        { 2, 0, 1125, 44, 148, 1920, 1080, 1, 148869143, { { "Off, PAL", 312, 312, P, 200, 10, false, false, 0, -1, NONE } } },
        { 8, 0, 1125, 44, 148, 1920, 1080, 1, 148071211, { { "Off, NTSC", 262, 262, N, 200, 10, false, false, 0, -1, NONE } } },
    };
    int left = argc > 1 ? atoi(argv[1]) : 100, skip = argc > 2 ? atoi(argv[2]) : 0;
    setvbuf(stdout, 0, _IOLBF, 0);
    for (const Run &r : runs) if (skip-- <= 0 && left-- > 0) run(r);
    printf(fails ? "FAIL c264 follow: %d\n" : "PASS c264 follow\n", fails);
    return fails != 0;
}
