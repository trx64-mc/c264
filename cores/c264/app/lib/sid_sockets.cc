// SPDX-License-Identifier: GPL-3.0-or-later
// The SID chips in the board's sockets (sid_sockets.h). The order and the byte sequences are trx64u's u64cfg.cc (its line numbers in software/trx64u/base): the start
// sid_types_detect :1250, detect_sids :1175, detect_fpgasid :679, detect_remakes :713, detect_osc3 :754, detect_dukestah :1156, the supply write_sid_sockets :1306. There
// the chips are reached through the C64's memory; here through the sequencer of sid_sockets.v, whose accesses are consecutive SID cycles by construction.
// Stricter than there: the supplies are switched off before the detection (the application's start did it already), and a socket without a chip is never supplied.
#include "sid_sockets.h"
#include "libapi.h"
#include "libfmt.h"
#include "drvtab.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const LibApi *g_api;
static bool g_done, g_ok;                                          // the detection ran; it ran to its end
static int g_type[2];
static bool g_new[2];
static int g_state[2];                                             // the supply that is set now (SID_SOCKET_*), -1: a write was refused, not known
static int g_chip[2] = { -1, -1 };                                 // a SIDKick: the emulation mode in the chip (byte 0 of its configuration), read at the start; -1 not known
static int g_in[2] = { -1, -1 };                                   // the mode written since the chip's last reset; -1 none
static const char *const kick_names[4] = { "6581", "8580", "8580 DigiBoost", "None" };
static bool g_store;                                               // the types differ from the stored ones: sid_sockets_use writes them
static bool g_bad;                                                 // a sequence did not end
static const char *g_why = "not looked at";                        // no detection: the reason, for the rows (T371)
struct Seen { bool looked; uint8_t fpga[2], sid[2], kick[6], saw[2]; };   // what the first look at a socket read, 0xFF where it was not read
static Seen g_seen[2];

const char *const sid_vol_names[SID_VOL_N] = {
    "Off", "-42 dB", "-36 dB", "-30 dB", "-27 dB", "-24 dB", "-18 dB", "-17 dB", "-16 dB", "-15 dB", "-14 dB", "-13 dB", "-12 dB", "-11 dB", "-10 dB", "-9 dB",
    "-8 dB", "-7 dB", "-6 dB", "-5 dB", "-4 dB", "-3 dB", "-2 dB", "-1 dB", "0 dB", "+1 dB", "+2 dB", "+3 dB", "+4 dB", "+5 dB", "+6 dB" };
static const uint8_t vol_gain[SID_VOL_N] = {                       // u64cfg.cc :379
    0x00, 0x01, 0x02, 0x04, 0x06, 0x08, 0x10, 0x12, 0x14, 0x17, 0x1a, 0x1d, 0x20, 0x24, 0x28, 0x2d,
    0x33, 0x39, 0x40, 0x48, 0x51, 0x5b, 0x66, 0x72, 0x80, 0x90, 0xa1, 0xb5, 0xcb, 0xe4, 0xff };
static const char *const type_names[SIDT_N] = { "None", "6581", "8580", "FPGASID", "SwinSID Ultimate", "ARMSID", "ARM2SID", "SidFx", "FPGASID Dukestah", "PDsid",
                                                "SIDKick (Teensy)", "SIDKick Pico" };

// The row of a socket: the chip; without one the six bytes a SIDKick answers with ("53 4B 10 09 03 0F" is the pico), so a chip that was missed tells why
static const char *type_state(int s)
{
    static char t[2][48];
    const uint8_t *k = g_seen[s].kick;
    if (!g_ok) {
        snprintf(t[s], sizeof(t[s]), "Not detected: %s", g_why);
    } else if (g_type[s] == SIDT_NONE && g_seen[s].looked) {
        snprintf(t[s], sizeof(t[s]), "None (%02X %02X %02X %02X %02X %02X)", k[0], k[1], k[2], k[3], k[4], k[5]);
    } else {
        const int m = g_in[s] >= 0 ? g_in[s] : g_chip[s];
        if ((g_type[s] != SIDT_KICK && g_type[s] != SIDT_KICK_PICO) || m < 0) {
            return type_names[g_type[s]];
        }
        snprintf(t[s], sizeof(t[s]), "%s, %s", type_names[g_type[s]], kick_names[m]);
    }
    return t[s];
}
bool sid_sockets_checked(void) { return g_ok; }
const char *sid_sockets_type_name(int type) { return type >= 0 && type < SIDT_N ? type_names[type] : "?"; }
int sid_sockets_type(int s) { return s == 0 || s == 1 ? g_type[s] : 0; }
bool sid_sockets_dual(int s)
{
    int t = sid_sockets_type(s);
    return t == SIDT_FPGASID || t == SIDT_ARM2SID || t == SIDT_KICK || t == SIDT_KICK_PICO;
}
bool sid_sockets_new_6581(unsigned mask)
{
    bool r = ((mask & 1) && g_new[0]) || ((mask & 2) && g_new[1]);
    g_new[0] = g_new[1] = false;
    return r;
}

static void logf2(const char *fmt, int a, int b)
{
    char t[96];
    snprintf(t, sizeof(t), fmt, a, b);
    g_api->log(t);
}
static void wait_ms(uint32_t ms) { g_api->sys->sleep_ms(ms); }
static void delay_us(uint32_t us)
{
    if (SVC_HAS(g_api->sys, delay_us)) {
        g_api->sys->delay_us(us);
    }
}

// ---- accesses to the chips: up to 16 in consecutive SID cycles
struct Acc { uint8_t op, data; };                                  // op: b7 read, b5 socket, b4:0 register
static void seq(const Acc *a, int n, uint8_t *out)
{
    if (g_bad || n < 1 || n > 16) {
        return;
    }
    DRV_sid_sockets_ptr_WR(0);
    for (int i = 0; i < n; i++) {
        DRV_sid_sockets_op_WR(a[i].op);
        DRV_sid_sockets_data_WR(a[i].data);
    }
    DRV_sid_sockets_seq_WR((uint8_t)(n - 1));
    int t = 0;
    while (DRV_sid_sockets_seq_RD() & 0x80) {
        delay_us(10);
        if (++t > 2000) {
            g_bad = true;
            return;
        }
    }
    for (int i = 0; i < n; i++) {
        if (a[i].op & 0x80) {
            DRV_sid_sockets_ptr_WR((uint8_t)i);
            *out++ = DRV_sid_sockets_data_RD();
        }
    }
}
static uint8_t sr_rd(int s, int r)
{
    Acc a = { (uint8_t)(0x80 | (s << 5) | r), 0 };
    uint8_t v = 0xFF;
    seq(&a, 1, &v);
    return v;
}
static void sr_wr(int s, int r, uint8_t v)
{
    Acc a = { (uint8_t)((s << 5) | r), v };
    seq(&a, 1, 0);
}

static int detect_fpgasid(int s)
{
    sr_wr(s, 25, 0xEE);
    sr_wr(s, 26, 0xAB);
    uint8_t id1 = sr_rd(s, 0), id2 = sr_rd(s, 1);
    sr_wr(s, 25, 0x00);
    sr_wr(s, 26, 0x00);
    if (!g_seen[s].looked) {
        g_seen[s].fpga[0] = id1;
        g_seen[s].fpga[1] = id2;
    }
    return id1 == 0x1D && id2 == 0xF5 ? SIDT_FPGASID : 0;
}

static int detect_remakes(int s)
{
    sr_wr(s, 29, 'S'); delay_us(10);
    sr_wr(s, 30, 'I'); delay_us(10);
    sr_wr(s, 31, 'D'); delay_us(10);
    wait_ms(10);
    uint8_t id1 = sr_rd(s, 27); delay_us(10);
    uint8_t id2 = sr_rd(s, 28); delay_us(10);
    const bool first = !g_seen[s].looked;
    if (first) {
        g_seen[s].looked = true;
        g_seen[s].sid[0] = id1;
        g_seen[s].sid[1] = id2;
    }
    if (id1 == 'S' && id2 == 'W') {
        sr_wr(s, 29, 0);
        return SIDT_SWINSID;
    }
    if (id1 == 'N' && id2 == 'O') {
        sr_wr(s, 31, 'I'); delay_us(10);
        sr_wr(s, 30, 'I'); delay_us(10);
        wait_ms(10);
        uint8_t l = sr_rd(s, 27); delay_us(10);
        sr_wr(s, 29, 0); delay_us(10);
        return l == 'L' || l == 'R' ? SIDT_ARM2SID : SIDT_ARMSID;
    }
    sr_wr(s, 29, 'P'); delay_us(10);
    sr_wr(s, 30, 'D'); delay_us(10);
    if (sr_rd(s, 30) == 'S') {
        sr_wr(s, 29, 0);                                           // closes its command mode, as trx64u's ck_read does
        return SIDT_PDSID;
    }
    uint8_t v[32];
    sr_wr(s, 0x1f, 0xff);
    for (int i = 0; i < 32; i++) {
        sr_wr(s, 0x1e, (uint8_t)(224 + i));
        v[i] = sr_rd(s, 0x1d);
    }
    sr_wr(s, 0x1f, 0xfd);
    if (first) {
        memcpy(g_seen[s].kick, v, sizeof(g_seen[s].kick));
    }
    static const uint8_t pico[] = { 0x53, 0x4b, 0x10, 0x09, 0x03, 0x0f };
    static const uint8_t teen[] = { 0x53, 0x49, 0x44, 0x4b, 0x09, 0x03, 0x0b };
    if (!memcmp(v, pico, sizeof(pico))) {
        return SIDT_KICK_PICO;
    }
    return !memcmp(v, teen, sizeof(teen)) ? SIDT_KICK : 0;
}

// The test of a real SID: voice 3's saw read four and nine cycles after its start (6581: 1, 2; 8580: 0, 2). It needs no supply but the board's 5 V.
static int detect_osc3(int s)
{
    uint8_t b = (uint8_t)(s << 5), p[32], r[2];
    const Acc a[12] = { { (uint8_t)(b | 0x12), 0x48 }, { (uint8_t)(b | 0x0F), 0x48 }, { (uint8_t)(b | 0x12), 0x24 }, { (uint8_t)(b | 0x1F), 0 }, { (uint8_t)(b | 0x1F), 0 },
                        { (uint8_t)(b | 0x1F), 0 }, { (uint8_t)(b | 0x9B), 0 }, { (uint8_t)(b | 0x1F), 0 }, { (uint8_t)(b | 0x1F), 0 }, { (uint8_t)(b | 0x1F), 0 },
                        { (uint8_t)(b | 0x1F), 0 }, { (uint8_t)(b | 0x9B), 0 } };
    for (int x = 0; x < 16; x++) {
        r[0] = r[1] = 0xFF;
        seq(a, 12, r);
        p[x] = r[0];
        p[16 + x] = r[1];
    }
    g_seen[s].saw[0] = p[1];
    g_seen[s].saw[1] = p[17];
    return sid_osc3_type(p);
}

// Socket 2's lines on SID 2 of the FPGASID in socket 1. trx64u writes the settings of its FPGASID page afterwards; here the three registers get back what they held.
static bool detect_dukestah(void)
{
    sr_wr(0, 25, 0x81); sr_wr(0, 26, 0x65);
    uint8_t m = sr_rd(0, 30), b1 = sr_rd(0, 28);
    sr_wr(0, 30, 4);
    sr_wr(0, 25, 0x82); sr_wr(0, 26, 0x65);
    uint8_t b2 = sr_rd(0, 28);
    sr_wr(0, 28, 3);
    sr_wr(0, 25, 0x81); sr_wr(0, 26, 0x65);
    sr_wr(0, 28, 5);
    sr_wr(1, 28, 13);
    sr_wr(0, 25, 0x82); sr_wr(0, 26, 0x65);
    bool is = (sr_rd(0, 28) & 15) == 13;
    sr_wr(0, 28, b2 & 15);
    sr_wr(0, 25, 0x81); sr_wr(0, 26, 0x65);
    sr_wr(0, 28, b1 & 15);
    sr_wr(0, 30, m);
    sr_wr(0, 25, 0x00); sr_wr(0, 26, 0x00);
    return is;
}

// 12 V hangs on this answer alone, so a 6581 is asked a second time, all probes: a replacement chip that was still starting at the first ones shows its name now, and
// one wrong read is no 6581. Two different answers: None.
static int confirm_6581(int s)
{
    int t = detect_fpgasid(s);
    if (!t) {
        wait_ms(100);
        t = detect_remakes(s);
    }
    return t ? t : detect_osc3(s) == SIDT_6581 ? SIDT_6581 : SIDT_NONE;
}

static void detect(int t[2])
{
    for (int s = 0; s < 2; s++) {
        t[s] = detect_fpgasid(s);
    }
    if (!t[0] || !t[1]) {
        wait_ms(100);
        for (int s = 0; s < 2; s++) {
            if (!t[s]) {
                t[s] = detect_remakes(s);
            }
        }
    }
    for (int k = 0; k < 3 && (!t[0] || !t[1]); k++) {
        for (int s = 0; s < 2; s++) {
            if (!t[s]) {
                t[s] = detect_osc3(s);
            }
        }
    }
    for (int s = 0; s < 2; s++) {
        if (t[s] == SIDT_6581) {
            t[s] = confirm_6581(s);
        }
    }
    if (t[0] == SIDT_FPGASID && !t[1] && detect_dukestah()) {
        t[0] = t[1] = SIDT_DUKESTAH;
    }
}

// ---- the SIDKick's own setting, its emulation mode (the first SID's). The chip's protocol (SIDKick-pico, Source/SKpico.c): $1F=$FF opens the configuration, $1E is the index,
// $1D reads or stores the byte there and steps it; $1D=$FE takes the stored bytes into use without writing the chip's flash. $FF there would write the flash: never sent.
static void kick_read(int s)
{
    uint8_t cfg[64];
    sr_wr(s, 0x1f, 0xff);
    sr_wr(s, 0x1e, 0);
    for (int i = 0; i < 64; i++) {
        cfg[i] = sr_rd(s, 0x1d);
    }
    sr_wr(s, 0x1f, 0xfd);
    if (g_bad) {
        return;
    }
    g_chip[s] = cfg[0] <= 3 ? cfg[0] : -1;
    char l[96];
    snprintf(l, sizeof(l), "[sid] socket %d SIDKick config: byte 0 %02X, 8 %02X, 54-56 %02X %02X %02X", s + 1, cfg[0], cfg[8], cfg[54], cfg[55], cfg[56]);
    g_api->log(l);
}

static bool is_kick(int s) { return g_type[s] == SIDT_KICK || g_type[s] == SIDT_KICK_PICO; }
bool sid_sockets_kick(void) { return is_kick(0) || is_kick(1); }
void sid_sockets_chip_reset(void) { g_in[0] = g_in[1] = -1; }

void sid_sockets_kick_mode(unsigned on, int mode)
{
    int want[2] = { -1, -1 };
    for (int s = 0; s < 2; s++) {
        if (!g_ok || !(on & (1u << s)) || !is_kick(s)) {
            continue;
        }
        const int w = mode >= 0 ? mode : g_in[s] >= 0 ? g_chip[s] : -1;      // as in the chip: only what this run changed goes back
        if (w >= 0 && w <= 3 && w != g_in[s]) {
            want[s] = w;
        }
    }
    if (want[0] < 0 && want[1] < 0) {
        return;
    }
    const uint8_t ctrl = DRV_sid_sockets_ctrl_RD();
    DRV_sid_sockets_ctrl_WR((uint8_t)(ctrl | 1));                  // the sequence runs; the machine's accesses do not reach the chips meanwhile
    wait_ms(100);
    for (int s = 0; s < 2; s++) {
        if (want[s] < 0) {
            continue;
        }
        sr_wr(s, 0x1f, 0xff);
        sr_wr(s, 0x1e, 0);
        sr_wr(s, 0x1d, (uint8_t)want[s]);
        sr_wr(s, 0x1d, 0xfe);
        wait_ms(20);
        sr_wr(s, 0x1f, 0xfd);
        if (!g_bad) {
            g_in[s] = want[s];
        }
    }
    DRV_sid_sockets_ctrl_WR(ctrl);
}

static bool supply(int s, const SidSupply &u)
{
    for (int k = 0; k < 3; k++) {
        if (g_api->board->sid_socket(s, u.state, u.shunt, u.caps) == 0) {
            g_state[s] = u.state;
            return true;
        }
        wait_ms(10);                                               // -2: the keyboard scan holds the bus
    }
    g_state[s] = -1;                                               // the next sid_sockets_use writes it again, whatever it asks for
    logf2("[sid] socket %d: the board refused the supply %d", s + 1, u.state);
    return false;
}

static const char *const store_key = "Pad SID sockets";           // the settings keep only extras named "Pad ", of at most 23 characters

void sid_sockets_start(bool keep)
{
    if (g_done || !g_api || !g_api->board || !g_api->sys) {
        return;
    }
    if (g_api->ctx && (g_api->ctx->state() & (CTX_STARTED | CTX_FROZEN))) {
        g_why = "machine was running";                             // never beside a running machine; the types stay None
        return;
    }
    g_done = true;
    g_chip[0] = g_chip[1] = g_in[0] = g_in[1] = -1;
    DRV_sid_sockets_en_WR(0);
    const SidSupply off = sid_supply(SIDT_NONE, false);
    memset(g_seen, 0xFF, sizeof(g_seen));
    g_seen[0].looked = g_seen[1].looked = false;
    bool safe = supply(0, off);
    safe = supply(1, off) && safe;
    const uint8_t id = DRV_sid_sockets_ident_RD();
    if (!safe || id != 0x53) {
        g_why = safe ? "no socket bus" : "supply refused";
        logf2("[sid] no detection, the sockets stay off: supplies switched off %d, ident of the bus 0x%02X (0x53)", safe, id);
        return;
    }
    DRV_port_lock_release_WR(1);
    DRV_sid_sockets_ctrl_WR(1);
    wait_ms(100);                                                  // RESET has just gone high: a SIDKick or an ARMSID starts its program first
    int t[2] = { 0, 0 };
    detect(t);
    bool kick = false;
    for (int s = 0; s < 2; s++) {
        if (t[s] == SIDT_KICK || t[s] == SIDT_KICK_PICO) {
            kick = true;
            kick_read(s);
        }
    }
    DRV_sid_sockets_ctrl_WR(0);
    // A SIDKick's lock stays open: RESET held low for seconds with the clock running makes it change its bus timing (4 s) or go back to factory settings (8 s), both written into its flash
    DRV_port_lock_release_WR(kick && !g_bad ? 1 : 0);
    for (int s = 0; s < 2; s++) {
        const Seen &e = g_seen[s];
        char l[160];
        snprintf(l, sizeof(l), "[sid] socket %d read: FPGASID %02X %02X, SID %02X %02X, SIDKick %02X %02X %02X %02X %02X %02X, saw %02X %02X", s + 1, e.fpga[0], e.fpga[1], e.sid[0], e.sid[1],
                 e.kick[0], e.kick[1], e.kick[2], e.kick[3], e.kick[4], e.kick[5], e.saw[0], e.saw[1]);
        g_api->log(l);
    }
    if (g_bad) {
        g_why = "bus did not answer";
        g_api->log("[sid] the detection did not end: the sockets stay off");
        return;
    }
    g_ok = true;
    logf2("[sid] socket 1 = %d, socket 2 = %d", t[0], t[1]);
    int old[2] = { 0, 0 };
    char v[24] = "";
    if (keep && g_api->settings && g_api->settings->extra_get(store_key, v, sizeof(v))) {
        char *e = 0;
        old[0] = (int)strtol(v, &e, 10);
        old[1] = e && *e == ' ' ? (int)strtol(e + 1, 0, 10) : 0;
    }
    for (int s = 0; s < 2; s++) {
        g_type[s] = t[s];
        g_new[s] = t[s] == SIDT_6581 && old[s] != SIDT_6581;
    }
    g_store = keep && (old[0] != t[0] || old[1] != t[1]);
}

unsigned sid_sockets_use(unsigned want, int vol, bool stereo, bool split)
{
    if (!g_ok) {
        return 0;
    }
    if (g_store && g_api->settings) {                              // after the core has taken a new 6581's row back: a stop between the two writes asks again at the next start
        char v[24];
        snprintf(v, sizeof(v), "%d %d", g_type[0], g_type[1]);
        g_api->settings->extra_set(store_key, v);
        g_store = false;
    }
    unsigned on = 0, now = DRV_sid_sockets_en_RD() & 3u;
    for (int s = 0; s < 2; s++) {
        if ((want & (1u << s)) && g_type[s] != SIDT_NONE) {
            on |= 1u << s;
        }
    }
    if (now & ~on) {
        DRV_sid_sockets_en_WR((uint8_t)(now & on));
    }
    for (int s = 0; s < 2; s++) {
        SidSupply u = sid_supply(g_type[s], (on >> s) & 1);
        if (g_state[s] != u.state && !supply(s, u)) {
            on &= ~(1u << s);
        }
    }
    uint32_t g = vol_gain[vol >= 0 && vol < SID_VOL_N ? vol : SID_VOL_0DB];
    // One chip: both ADC channels on both sides, so it is heard whichever channel its socket has. Stereo: trx64u's bytes of "Left 3" and "Right 3" (u64cfg.cc pan_ctrl:
    // "Left 3" = 79 to the left gain, 243 to the right one). Heard on the board (T37, 2026-10-15): socket 1 with them is on the left, on HDMI and on the headphone jack.
    stereo = stereo && (on == 3 || (split && (on & 1)));
    uint32_t a = stereo ? (g * 0x80u * 79u + (1u << 14)) >> 15 : g, b = stereo ? (g * 0x80u * 243u + (1u << 14)) >> 15 : g;
    DRV_sid_sockets_gain_s1l_WR((uint8_t)a);
    DRV_sid_sockets_gain_s1r_WR((uint8_t)b);
    DRV_sid_sockets_gain_s2l_WR((uint8_t)b);
    DRV_sid_sockets_gain_s2r_WR((uint8_t)a);
    DRV_sid_sockets_ctrl_WR(split ? 2 : 0);
    DRV_port_lock_release_WR(on || sid_sockets_kick() ? 1 : 0);    // locked: the port's RESET is low, so a chip that nobody plays is silent; a SIDKick: open (sid_sockets_start)
    DRV_sid_sockets_en_WR((uint8_t)on);
    return on;
}

static const char *state_s1(CoreCtx *) { return type_state(0); }
static const char *state_s2(CoreCtx *) { return type_state(1); }
static const LibStateDecl states[] = { { "sid.socket1", state_s1 }, { "sid.socket2", state_s2 } };

extern "C" int sid_sockets_register(const LibApi *api, LibRecord *out)
{
    if (api->abi_major != U2A_ABI_MAJOR) {
        return 1;
    }
    g_api = api;
    out->states = states;
    out->nstates = 2;
    return 0;
}
