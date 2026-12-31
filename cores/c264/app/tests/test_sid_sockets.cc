// The SID chips in the board's sockets (sid_sockets.cc) and the C264's rows over them (c264.cc), against models of the sequencer (sid_sockets.v), of the chips and of the
// supply's expander. After every register write and every supply write the rule is checked that matters: 12 V only for a 6581, none while the chips are looked at, no chip
// enabled without its supply. The start is the base's own (boot.cc, regset.cc), so the order "settings before the machine runs" is the board's.
#include <algorithm>
#include "cbm_rig.h"
#include "drive_model.h"
#include "d1541_drive.h"
#include "settings.h"
#include "regset.h"
#include "libapi.h"
#include "drvtab.h"

static uint8_t bench_rd(uint32_t a);
static void bench_wr(uint32_t a, uint8_t v);
struct RegAt {
    uint32_t a;
    RegAt operator*() const { return *this; }
    operator uint8_t() const { return bench_rd(a); }
    void operator=(uint8_t v) const { bench_wr(a, v); }
};
static inline RegAt reg_at(uint32_t a) { RegAt r = { a }; return r; }
#undef DRV_PTR
#define DRV_PTR(type, addr) reg_at(addr)
#include "../lib/sid_sockets.cc"

extern const CoreDesc c264_desc;
const CoreDesc *const core_table[] = { &c264_desc, 0 };

// ---- a chip: register writes and reads in SID cycles
struct Chip {
    int kind = SIDT_NONE;
    int osc_as = 0;                      // a replacement chip that plays the 6581 / 8580 in voice 3 (SIDT_6581, SIDT_8580)
    int deaf = 0;                        // its own registers answer only after this many reads (a chip that still starts)
    uint8_t r[32], b2[32];               // b2: the FPGASID's second bank
    uint32_t acc = 0, acc_q = 0;
    int reads = 0;
    // a SIDKick: its flash, the configuration in its RAM, the mode it plays (changed by $1D=$FE and a restart alone), the bytes written to the configuration
    uint8_t flash[64], cfg[64], applied = 1;
    bool conf = false;
    int idx = 0, stores = 0, writes = 0;
    Chip() { memset(r, 0x5A, 32); memset(b2, 0, 32); b2[28] = 0x27; r[28] = 0x31; r[30] = 0x81; memset(flash, 0, sizeof(flash)); flash[0] = 1; restart(); }
    void restart() { memcpy(cfg, flash, sizeof(cfg)); applied = flash[0]; conf = false; }         // after a long reset or a closed lock
    bool kick() const { return kind == SIDT_KICK || kind == SIDT_KICK_PICO; }
    void tick() { acc_q = acc; acc = (r[18] & 8) ? 0 : (acc + (uint32_t)(r[15] << 8 | r[14])) & 0xFFFFFF; }
    bool magic(uint8_t a, uint8_t b) const { return r[25] == a && r[26] == b; }
    void wr(int g, uint8_t v)
    {
        if (kind == SIDT_FPGASID && magic(0x82, 0x65) && g >= 28) { b2[g] = v; return; }
        writes++;
        if (kick()) {
            if (g == 31 && v == 0xFF) { conf = true; return; }
            if (g == 31 && v == 0xFD) { conf = false; return; }
            if (conf && g == 30) { idx = v; return; }
            if (conf && g == 29) {
                if (v == 0xFF) { printf("FAIL $FF to a SIDKick's $1D: its flash is written\n"); g_fails++; }
                else if (v == 0xFE) applied = cfg[0];
                else { cfg[idx++ & 63] = v; stores++; }
                return;
            }
        }
        r[g] = v;
        if (g == 18 && (v & 8)) acc = acc_q = 0;
    }
    uint8_t rd(int g)
    {
        if (kind == SIDT_NONE) return 0xFF;
        reads++;
        const int osc = kind == SIDT_6581 || kind == SIDT_8580 ? kind : osc_as;
        if (g == 27 && osc && !(r[29] == 'S' && kind > SIDT_8580)) return (uint8_t)((osc == SIDT_6581 ? acc : acc_q) >> 16);
        if (deaf > 0) { deaf--; return 0; }
        const bool sid = r[29] == 'S' && r[30] == 'I' && r[31] == 'D', sii = r[29] == 'S' && r[30] == 'I' && r[31] == 'I';
        switch (kind) {
        case SIDT_FPGASID:
            if (magic(0xEE, 0xAB)) return g == 0 ? 0x1D : g == 1 ? 0xF5 : 0;
            return magic(0x82, 0x65) && g >= 28 ? b2[g] : r[g];
        case SIDT_SWINSID: return sid && g == 27 ? 'S' : sid && g == 28 ? 'W' : 0;
        case SIDT_ARMSID: case SIDT_ARM2SID:
            if (sid) return g == 27 ? 'N' : g == 28 ? 'O' : 0;
            return sii && g == 27 && kind == SIDT_ARM2SID ? 'L' : 0;
        case SIDT_PDSID: return r[29] == 'P' && r[30] == 'D' && g == 30 ? 'S' : 0;
        case SIDT_KICK: case SIDT_KICK_PICO: {
            static const uint8_t p[] = { 0x53, 0x4b, 0x10, 0x09, 0x03, 0x0f, 0 }, t[] = { 0x53, 0x49, 0x44, 0x4b, 0x09, 0x03, 0x0b };
            if (!conf || g != 29) return 0;
            const int at = idx++, i = at - 0xE0;
            if (at < 64) return cfg[at];
            return i >= 0 && i < 7 ? (kind == SIDT_KICK ? t[i] : p[i]) : 0;
        }
        default: return 0;
        }
    }
};

// ---- the board: the sequencer's registers, the port lock, the expander with one control byte for both sockets (libsvc.cc sid_socket)
struct Board {
    Chip chip[2];
    bool adapter = false;                // the Dukestah adapter: socket 2's lines on SID 2 of the FPGASID in socket 1
    uint8_t reg[16], sq[16][2], res[16], lock = 0;
    int ptr = 0;
    bool stuck = false;
    int seqs = 0, stuck_at = -1;         // the sequence that never ends
    int nread = 0, bad_read = -1; uint8_t bad_val = 0;      // one read gives another byte
    uint8_t shadow = 0, pins = 0;        // the base's control byte, the expander's outputs
    int calls = 0, refuse_from = -1, refuse_n = 0;          // sid_socket answers -2 for these calls
    int nack_at = -1;                    // the expander does not take this write; the base cannot tell and answers 0
    bool nack_rule = false;              // a lost write leaves the old supply: then only the 12 V rule is checked
    int bad = 0;
    Board() { memset(reg, 0, 16); memset(sq, 0, sizeof(sq)); memset(res, 0, 16); }
    void restart() { chip[0].restart(); chip[1].restart(); }
    int volt(int s) const { int n = (pins >> (4 * s)) & 3; return n == 3 ? 12 : n == 2 ? 9 : 0; }
    void rule(const char *where)
    {
        for (int s = 0; s < 2; s++) {
            const char *w = 0;
            if (volt(s) == 12 && chip[s].kind != SIDT_6581) w = "12 V on a chip that is no 6581";
            if (!nack_rule && !g_ok && (reg[2] & 1) && volt(s)) w = "a supply is on while the chips are looked at";
            if (!nack_rule && ((reg[1] >> s) & 1) && !volt(s)) w = "a socket is enabled without its supply";
            if (!nack_rule && ((reg[1] >> s) & 1) && !lock) w = "a socket is enabled behind the port lock";
            if (w && bad++ < 5) printf("FAIL %s (socket %d, chip %d, %s)\n", w, s + 1, chip[s].kind, where);
        }
    }
    uint8_t rd(uint32_t o)
    {
        switch (o) {
        case 0: return 0x53;
        case 3: return stuck ? 0x80 : 0;
        case 6: return res[ptr];
        default: return reg[o & 15];
        }
    }
    void wr(uint32_t o, uint8_t v)
    {
        reg[o & 15] = v;
        if (o == 4) ptr = v & 15;
        if (o == 6) { sq[ptr][0] = reg[5]; sq[ptr][1] = v; ptr = (ptr + 1) & 15; }
        if (o == 3) run(v & 15);
        rule("register");
    }
    void run(int last)
    {
        CHECK((reg[2] & 1) && lock);
        if (seqs++ == stuck_at) stuck = true;
        if (stuck) return;
        for (int i = 0; i <= last; i++) {
            chip[0].tick(); chip[1].tick();
            const int s = (sq[i][0] >> 5) & 1, g = sq[i][0] & 31;
            if (sq[i][0] & 0x80) {
                res[i] = chip[s].rd(g);
                if (nread++ == bad_read) res[i] = bad_val;
            } else if (chip[s].kind) {
                chip[s].wr(g, sq[i][1]);
            } else if (s == 1 && adapter && g >= 28) {
                chip[0].b2[g] = sq[i][1];
            }
        }
    }
    int supply(int s, int state, bool shunt, bool caps)
    {
        CHECK(s >= 0 && s < 2 && state >= SID_SOCKET_OFF && state <= SID_SOCKET_ON_TYPE1);
        const int n = calls++;
        if (refuse_from >= 0 && n >= refuse_from && n < refuse_from + refuse_n) return -2;
        uint8_t nib = (uint8_t)((state == SID_SOCKET_OFF ? 0 : state == SID_SOCKET_ON ? 2 : 3) | (shunt ? 4 : 0) | (caps ? 0 : 8));
        shadow = s ? (uint8_t)((shadow & 0x0F) | (nib << 4)) : (uint8_t)((shadow & 0xF0) | nib);
        if (n != nack_at) pins = shadow;
        rule("supply");
        return 0;
    }
};
static Board *g_b;
static CoreCtx *g_c;
static uint8_t bench_rd(uint32_t a) { return a == DRV_port_lock_ADDR ? g_b->lock : g_b->rd(a - DRV_sid_sockets_ADDR); }
static void bench_wr(uint32_t a, uint8_t v)
{
    if (a == DRV_port_lock_ADDR) { g_b->lock = v; if (!v) g_b->restart(); return; }
    g_b->wr(a - DRV_sid_sockets_ADDR, v);
}

// ---- the services the library calls
static void a_log(const char *) { }
static void a_sleep(uint32_t) { }
static void a_us(uint32_t) { }
static uint32_t a_state(void) { return g_c && g_c->started ? CTX_STARTED : 0; }
static bool a_get(const char *k, char *v, int n) { return g_c && g_c->settings && g_c->settings->extra_get(k, v, n); }
static bool a_set(const char *k, const char *v) { return g_c && g_c->settings && g_c->settings->extra_set(k, v); }
static int a_sock(int s, int state, bool shunt, bool caps) { return g_b->supply(s, state, shunt, caps); }
static SvcSys t_sys; static SvcSettings t_set; static SvcCtx t_ctx; static SvcBoard t_board; static LibApi t_api; static LibRecord t_rec;
static void lib_new(Board *b, CoreCtx *c)          // the application starts: its memory is new, u64ii_init has written 0 to the expander, the bitstream's registers are 0
{
    g_b = b; g_c = c;
    b->shadow = b->pins = 0; b->lock = 0; b->stuck = false; memset(b->reg, 0, 16);
    g_done = g_ok = g_bad = g_store = false; g_why = "not looked at"; memset(g_seen, 0, sizeof(g_seen));
    g_chip[0] = g_chip[1] = g_in[0] = g_in[1] = -1;
    for (int s = 0; s < 2; s++) { g_type[s] = 0; g_new[s] = false; g_state[s] = SID_SOCKET_OFF; }
    t_sys.size = sizeof(t_sys); t_sys.sleep_ms = a_sleep; t_sys.delay_us = a_us;
    t_set.size = sizeof(t_set); t_set.extra_get = a_get; t_set.extra_set = a_set;
    t_ctx.size = sizeof(t_ctx); t_ctx.state = a_state;
    t_board.size = sizeof(t_board); t_board.sid_socket = a_sock;
    t_api.struct_size = sizeof(t_api); t_api.abi_major = U2A_ABI_MAJOR; t_api.log = a_log; t_api.sys = &t_sys; t_api.settings = &t_set; t_api.ctx = &t_ctx; t_api.board = &t_board;
    CHECK_EQ(sid_sockets_register(&t_api, &t_rec), 0);
}

// ---- the whole start of the C264's application over a file system that outlives it
struct Io264 : CbmIo {
    std::vector<uint8_t> arr[6];
    DriveModel dm;
    Io264() : CbmIo(0x0A4, 0xEF) { for (auto &a : arr) a.assign(16384, 0); }
    uint16_t boot_txttab() { return 0x1001; }
    void rom_write(uint32_t off, const void *p, uint32_t n) { memcpy(&arr[regs[0x0B0] % 6][off], p, n); }
    void rom_read(uint32_t off, void *p, uint32_t n) { memcpy(p, &arr[regs[0x0B0] % 6][off], n); }
    void drv_wr(uint32_t off, uint8_t v) { dm.wr(off, v); }
    bool drv_present() { return dm.present; }
    uint8_t drv_rd(uint32_t off) { return dm.rd(off); }
    void ddr_abs_write(uint32_t a, const void *p, uint32_t n) { dm.abs_write(a, p, n); }
    void ddr_abs_read(uint32_t a, void *p, uint32_t n) { dm.abs_read(a, p, n); }
    uint8_t *drv_buffer(uint32_t bytes, uint32_t *phys) { return dm.buffer(bytes, phys); }
    bool found_first = false;                       // the detection was through when the machine was let go for the first time
    int unresets = 0;
    void latch() { if (!unresets++) found_first = g_done; g_b->restart(); }          // the machine is let go: its reset has restarted a SIDKick
};
struct App {
    Io264 io; PxRec px; CoreCtx c; Settings *st; Video *vid; BoundedUi ui;
    App(FakeFs &fs, Board &b, int mode = SS_NORMAL, FlashLayer *host = 0)
    {
        memset(&c, 0, sizeof(c));
        c.desc = &c264_desc; c.io = &io; c.fs = &fs;
        fs.put("/usb0/roms/c16/kernal.bin", Bytes(16384, 1));
        fs.put("/usb0/roms/c16/basic.bin", Bytes(16384, 2));
        st = new Settings(c264_desc.settings, c264_desc.nsettings, c264_desc.store, &fs, "/sd/cores/c264.cfg", host);
        settings_start(st, mode);
        c.settings = st;
        vid = new Video(c264_desc.video, &px, &io);
        c.video = vid;
        lib_new(&b, &c);
    }
    bool boot() { return boot_start(&c, &ui) == BOOT_RUNNING; }
    void row(const char *key, int v) { st->set(st->find(key), v); regset_apply_setting(&c, st->find(key)); }
    int val(const char *key) { return st->value(st->find(key)); }
    bool asked() { return c.notice_pending && strstr(c.notice, "SID changed"); }
    const char *plays() { return ops_state(&c, "c264.sid_plays"); }
    ~App() { delete vid; delete st; }
};
static std::string cfg(const std::string &lines) { return std::string("[") + c264_desc.store + "]\n" + lines; }
static const char *const CFG = "/sd/cores/c264.cfg";

static int volts(int t) { return t == SIDT_6581 ? 12 : t == SIDT_NONE ? 0 : 9; }

int main()
{
    int bad = 0;
    // ---- the decision alone: 12 V from one type and one state
    for (int t = -3; t < SIDT_N + 8; t++) {
        for (int u = 0; u < 2; u++) {
            SidSupply s = sid_supply(t, u != 0);
            CHECK_EQ(s.state == SID_SOCKET_ON_TYPE1, u && t == SIDT_6581);
            CHECK_EQ(s.state == SID_SOCKET_OFF, !u || t <= SIDT_NONE || t >= SIDT_N);
            CHECK_EQ(s.shunt, u && t == SIDT_6581);
        }
    }
    CHECK_EQ(sid_supply(SIDT_8580, true).caps, 1);
    CHECK_EQ(sid_supply(SIDT_6581, true).caps, 0);

    // ---- S5, S6 every pair of chips: named right, each with its own supply out of the one control byte, and off again
    const int kinds[] = { SIDT_NONE, SIDT_6581, SIDT_8580, SIDT_FPGASID, SIDT_SWINSID, SIDT_ARMSID, SIDT_ARM2SID, SIDT_PDSID, SIDT_KICK, SIDT_KICK_PICO };
    for (int k1 : kinds) {
        for (int k2 : kinds) {
            Board b; b.chip[0].kind = k1; b.chip[1].kind = k2;
            for (int s = 0; s < 2; s++) if (b.chip[s].kind > SIDT_8580) b.chip[s].osc_as = s ? SIDT_6581 : SIDT_8580;
            lib_new(&b, 0);
            sid_sockets_start(true);
            if (sid_sockets_type(0) != k1 || sid_sockets_type(1) != k2) { printf("FAIL chips %d %d named %d %d\n", k1, k2, sid_sockets_type(0), sid_sockets_type(1)); g_fails++; }
            const int kick = k1 == SIDT_KICK || k1 == SIDT_KICK_PICO || k2 == SIDT_KICK || k2 == SIDT_KICK_PICO;       // its lock stays open
            CHECK(b.reg[2] == 0 && b.lock == kick && b.reg[1] == 0 && b.volt(0) == 0 && b.volt(1) == 0);
            for (unsigned want : { 1u, 3u, 2u, 0u, 3u, 1u }) {
                unsigned on = sid_sockets_use(want, SID_VOL_0DB, want == 3, false);
                CHECK_EQ(on, (want & 1 && k1 ? 1u : 0u) | (want & 2 && k2 ? 2u : 0u));
                CHECK_EQ(b.reg[1], on);
                CHECK_EQ(b.lock, on || kick ? 1 : 0);
                CHECK_EQ(b.volt(0), want & 1 ? volts(k1) : 0);
                CHECK_EQ(b.volt(1), want & 2 ? volts(k2) : 0);
            }
            bad += b.bad;
        }
    }
    {   // the nibbles: 6581 12 V, shunt, 470 pF; 8580 9 V, no shunt, 22 nF; another chip 9 V, no shunt, 470 pF
        Board b; b.chip[0].kind = SIDT_6581; b.chip[1].kind = SIDT_8580; lib_new(&b, 0); sid_sockets_start(true); sid_sockets_use(3, SID_VOL_0DB, true, false);
        CHECK_EQ(b.pins, 0x2F);
        CHECK(b.reg[9] == 0x28 && b.reg[8] == 0x7A && b.reg[11] == 0x7A && b.reg[10] == 0x28);         // trx64u's Left 3 for socket 1, Right 3 for socket 2
        sid_sockets_use(1, SID_VOL_0DB, true, false);
        CHECK(b.reg[9] == 0x80 && b.reg[8] == 0x80);                                                  // one chip alone: both sides
        Board k; k.chip[0].kind = SIDT_KICK_PICO; lib_new(&k, 0); sid_sockets_start(true); sid_sockets_use(1, 0, false, false);
        CHECK_EQ(k.pins & 15, 0x0A);
        CHECK(k.reg[8] == 0 && k.reg[9] == 0);
        CHECK(sid_sockets_dual(0) && !sid_sockets_dual(1));
    }
    {   // the Dukestah adapter: named, 9 V, and the FPGASID has its settings back
        Board b; b.chip[0].kind = SIDT_FPGASID; b.adapter = true; lib_new(&b, 0); sid_sockets_start(true);
        CHECK(sid_sockets_type(0) == SIDT_DUKESTAH && sid_sockets_type(1) == SIDT_DUKESTAH);
        CHECK(b.chip[0].r[28] == 0x01 && b.chip[0].r[30] == 0x81 && b.chip[0].b2[28] == 0x07);     // register 28 is a value of four bits (trx64u's fsid_bytes): the upper ones are written as 0
        CHECK_EQ(sid_sockets_use(3, SID_VOL_0DB, true, false), 3);
        CHECK(b.volt(0) == 9 && b.volt(1) == 9);
        bad += b.bad;
    }

    // ---- S6 the detection breaks off: at every one of its sequences, with each chip beside a 6581
    for (int k : { SIDT_6581, SIDT_8580, SIDT_KICK_PICO, SIDT_NONE }) {
        Board probe; probe.chip[0].kind = SIDT_6581; probe.chip[1].kind = k; lib_new(&probe, 0); sid_sockets_start(true);
        CHECK(probe.seqs > 100);
        for (int n = 0; n < probe.seqs; n++) {
            Board b; b.chip[0].kind = SIDT_6581; b.chip[1].kind = k; b.stuck_at = n; lib_new(&b, 0);
            sid_sockets_start(true);
            const bool off = !sid_sockets_type(0) && !sid_sockets_type(1) && !sid_sockets_use(3, SID_VOL_0DB, true, false) && !b.volt(0) && !b.volt(1) && !b.lock && !b.reg[1] && !b.reg[2];
            if (!off) { printf("FAIL sequence %d stuck, chip %d: not everything is off\n", n, k); g_fails++; break; }
            sid_sockets_start(true);                                                                       // no second try in this start
            CHECK_EQ(b.seqs, n + 1);
            bad += b.bad;
        }
        // one wrong byte at every read, each value that means something to a test: an 8580 beside a 6581 is never a 6581
        for (int v : { 0, 1, 2, 0xFF, (int)'S', (int)'N', (int)'L' }) {
            for (int n = 0; n < probe.nread; n++) {
                Board b; b.chip[0].kind = SIDT_6581; b.chip[1].kind = k; b.bad_read = n; b.bad_val = (uint8_t)v; lib_new(&b, 0);
                sid_sockets_start(true);
                sid_sockets_use(3, SID_VOL_0DB, true, false);
                if (k != SIDT_6581 && sid_sockets_type(1) == SIDT_6581) { printf("FAIL chip %d taken for a 6581 (read %d = %d)\n", k, n, v); g_fails++; }
                bad += b.bad;
            }
        }
    }
    // ---- S6 a replacement chip that answers like a 6581 while it still starts: its name counts
    for (int k : { SIDT_KICK_PICO, SIDT_KICK, SIDT_ARMSID, SIDT_SWINSID, SIDT_PDSID }) {
        for (int deaf = 0; deaf < 40; deaf++) {
            Board b; b.chip[1].kind = k; b.chip[1].osc_as = SIDT_6581; b.chip[1].deaf = deaf; lib_new(&b, 0);
            sid_sockets_start(true);
            sid_sockets_use(2, SID_VOL_0DB, false, false);
            CHECK(sid_sockets_type(1) == k);
            CHECK_EQ(b.volt(1), 9);
            bad += b.bad;
        }
    }

    // ---- S6 the board refuses: at the start up to two times it goes on, three times nothing is looked at; later the socket stays off and the next choice tries again
    for (int from = 0; from < 2; from++) {
        for (int n = 1; n < 8; n++) {
            Board b; b.chip[0].kind = SIDT_6581; b.chip[1].kind = SIDT_8580; b.refuse_from = from; b.refuse_n = n; lib_new(&b, 0);
            sid_sockets_start(true);
            CHECK_EQ(b.seqs != 0, n < 3);
            CHECK_EQ(sid_sockets_use(3, SID_VOL_0DB, true, false), n < 3 ? 3u : 0u);
            bad += b.bad;
        }
    }
    for (int from = 0; from < 24; from++) {
        for (int n = 1; n < 12; n++) {
            Board b; b.chip[0].kind = SIDT_6581; b.chip[1].kind = SIDT_8580; lib_new(&b, 0);
            sid_sockets_start(true);
            b.refuse_from = b.calls + from; b.refuse_n = n;
            const unsigned seqw[] = { 1, 2, 3, 0, 2, 1, 0, 3, 1 };
            for (unsigned w : seqw) CHECK_EQ(sid_sockets_use(w, SID_VOL_0DB, w == 3, false) & ~w, 0);
            b.refuse_from = -1;
            CHECK_EQ(sid_sockets_use(2, SID_VOL_0DB, false, false), 2);
            CHECK(b.volt(0) == 0 && b.volt(1) == 9);                                                  // a refused "off" was written again
            CHECK_EQ(sid_sockets_use(0, SID_VOL_0DB, false, false), 0);
            CHECK(b.volt(0) == 0 && b.volt(1) == 0);
            bad += b.bad;
        }
    }
    // ---- S6 a write the expander loses and nobody notices: still never 12 V on another chip
    for (int n = 0; n < 14; n++) {
        for (int k : { SIDT_8580, SIDT_KICK_PICO, SIDT_NONE }) {
            Board b; b.chip[0].kind = k; b.chip[1].kind = SIDT_6581; b.nack_at = n; b.nack_rule = true; lib_new(&b, 0);
            sid_sockets_start(true);
            for (unsigned w : { 2u, 1u, 3u, 0u, 3u, 1u }) sid_sockets_use(w, SID_VOL_0DB, w == 3, false);
            bad += b.bad;
        }
    }
    {   // S6 beside a running machine nothing is looked at and nothing is supplied
        Board b; b.chip[0].kind = SIDT_6581; CoreCtx c; memset(&c, 0, sizeof(c)); c.started = true; lib_new(&b, &c);
        sid_sockets_start(true);
        CHECK(b.seqs == 0 && sid_sockets_use(3, SID_VOL_0DB, true, false) == 0 && b.volt(0) == 0);
    }

    // ================ the application: its real start, its settings file
    {   // the order: the types are known before the machine is let go, and the stored choice plays at once
        FakeFs fs; fs.put_text(CFG, cfg("SID card=Socket 2\nPad SID sockets=0 2\n"));
        Board b; b.chip[1].kind = SIDT_8580;
        App a(fs, b);
        CHECK(!g_done && b.seqs == 0);
        CHECK(a.boot());
        CHECK(a.io.found_first && a.io.unresets == 1);
        CHECK(b.reg[1] == 2 && b.volt(1) == 9 && a.io.regs[0xB8] == 2 && a.io.regs[0xB4] == 0);
        CHECK_STR(a.plays(), "8580 in socket 2");
        const int n = b.seqs;
        char msg[160];
        CHECK_EQ(boot_cold_reset(&a.c, msg, sizeof(msg)), 0);                                          // the machine's reset neither looks again nor touches the supply
        CHECK(b.seqs == n && b.reg[1] == 2 && b.volt(1) == 9);
        bad += b.bad;
    }
    {   // S10 without a stored value, and with those of 0.5.0 and of the card: no socket is supplied, the emulated card as before
        const struct { const char *text; int chip; const char *plays; } was[] = { { "", 0, "Off" }, { "SID card=Off\n", 0, "Off" }, { "SID card=6581\n", 1, "reDIP:SID, 6581" }, { "SID card=8580\n", 2, "reDIP:SID, 8580" } };
        for (auto &w : was) {
            FakeFs fs; fs.put_text(CFG, cfg(w.text));
            Board b; b.chip[0].kind = SIDT_8580; b.chip[1].kind = SIDT_6581;
            App a(fs, b);
            CHECK(a.boot());
            CHECK(a.io.regs[0xB4] == w.chip && a.io.regs[0xB8] == 0 && b.reg[1] == 0 && b.volt(0) == 0 && b.volt(1) == 0);
            CHECK_STR(a.plays(), w.plays);
            CHECK(!a.asked());
            CHECK(ops_state(&a.c, "c264.sid_nodac") == 0);
            bad += b.bad;
        }
    }
    {   // S7 a 6581 the last start did not see: Off, a notice; the person's choice then gives it 12 V, and the next start plays it
        FakeFs fs; fs.put_text(CFG, cfg("SID card=Socket 1\nPad SID sockets=2 0\n"));
        {
            Board b; b.chip[0].kind = SIDT_6581;
            App a(fs, b);
            CHECK(a.boot());
            CHECK(a.val("SID card") == 0 && b.volt(0) == 0 && b.reg[1] == 0 && a.io.regs[0xB8] == 0);
            CHECK(a.asked());
            CHECK_STR(sid_sockets_type_name(sid_sockets_type(0)), "6581");
            a.row("SID card", 3);
            CHECK(a.val("SID card") == 3 && b.volt(0) == 12 && b.reg[1] == 1 && a.io.regs[0xB8] == 1);
            bad += b.bad;
        }
        Board b; b.chip[0].kind = SIDT_6581;
        App a(fs, b);
        CHECK(a.boot());
        CHECK(a.val("SID card") == 3 && b.volt(0) == 12 && !a.asked());
        bad += b.bad;
    }
    // ---- S6, S7 a start that did not read the stored settings (the boot menu's fallback start, RESTORE held) keeps nothing about the chips: the next normal start still asks
    for (int mode : { (int)SS_FALLBACK, (int)SS_RESTORE }) {
        for (const char *known : { "Pad SID sockets=2 0\n", "Pad SID sockets=0 0\n", "" }) {
            for (int act = 0; act < 4; act++) {              // in that start: nothing, another row, a save on purpose, the socket chosen
                FakeFs fs; const std::string text = cfg(std::string("SID card=Socket 1\n") + known); fs.put_text(CFG, text);
                {
                    Board b; b.chip[0].kind = SIDT_6581;
                    App a(fs, b, mode);
                    CHECK(a.boot());
                    CHECK(a.val("SID card") == 0 && b.volt(0) == 0 && b.reg[1] == 0 && !a.asked());
                    CHECK_STR(sid_sockets_type_name(sid_sockets_type(0)), "6581");
                    CHECK(!g_store && fs.text(CFG) == text);
                    if (act == 1) a.row("SID clock", 1);
                    if (act == 2) CHECK(a.st->save());
                    if (act == 3) { a.row("SID card", 3); CHECK(b.volt(0) == 12); CHECK(a.st->save()); }
                    CHECK(act == 3 || b.volt(0) == 0);
                    bad += b.bad;
                }
                Board b; b.chip[0].kind = SIDT_6581;
                App a(fs, b);
                CHECK(a.boot());
                CHECK(a.val("SID card") == 0 && b.volt(0) == 0);
                CHECK(a.asked() || (mode == SS_RESTORE && act == 2));         // that save wrote the defaults: the card is off in the file
                a.row("SID card", 3);
                CHECK_EQ(b.volt(0), 12);
                bad += b.bad;
            }
        }
        // the host's own default names the socket: Off for this start, asked, and nothing is written (safe mode reads the host's settings neither)
        struct Host : FlashLayer { bool get(const char *, const char *key, char *v, int n) { if (strcmp(key, "SID card")) return false; snprintf(v, n, "Socket 1"); return true; } } host;
        FakeFs fs; const std::string text = cfg("SID clock=C64\nPad SID sockets=1 0\n"); fs.put_text(CFG, text);
        Board b; b.chip[0].kind = SIDT_6581;
        App a(fs, b, mode, &host);
        CHECK(a.boot());
        CHECK(a.val("SID card") == 0 && b.volt(0) == 0 && a.asked() == (mode == SS_FALLBACK) && fs.text(CFG) == text);
        bad += b.bad;
    }
    {   // a 6581 that is new while the card is off: the person's first choice counts, it is not asked twice
        FakeFs fs; Board b; b.chip[0].kind = SIDT_6581;
        App a(fs, b);
        CHECK(a.boot() && !a.asked());
        a.row("SID card", 3);
        CHECK(a.val("SID card") == 3 && b.volt(0) == 12);
        bad += b.bad;
    }
    // ---- S6 the stored types are old, wrong or rubbish: the supply follows the chip that was found, never the file
    for (const char *t : { "1 1", "1 0", "0 1", "2 2", "", "x", "1", "99 -7", "1 1 1", "4294967297 1" }) {
        for (int k1 : { SIDT_NONE, SIDT_6581, SIDT_8580, SIDT_KICK_PICO }) {
            for (int k2 : { SIDT_NONE, SIDT_6581, SIDT_8580 }) {
                FakeFs fs; fs.put_text(CFG, cfg(std::string("SID card=Sockets 1 and 2 (stereo)\nPad SID sockets=") + t + "\n"));
                Board b; b.chip[0].kind = k1; b.chip[1].kind = k2;
                App a(fs, b);
                CHECK(a.boot());
                const bool on = a.val("SID card") == 5;
                CHECK(b.volt(0) == (on ? volts(k1) : 0) && b.volt(1) == (on ? volts(k2) : 0));
                bad += b.bad;
            }
        }
    }
    // ---- S6 the board stops between two writes of the settings file: whatever is on the card, the next start gives a new 6581 no 12 V unasked
    for (int cut = 0; cut < 6; cut++) {
        FakeFs fs; fs.put_text(CFG, cfg("SID card=Socket 1\nPad SID sockets=2 0\n"));
        { Board b; b.chip[0].kind = SIDT_6581; App a(fs, b); fs.mut_budget = cut; a.boot(); bad += b.bad; }
        fs.mut_budget = -1;
        Board b; b.chip[0].kind = SIDT_6581;
        App a(fs, b);
        CHECK(a.boot());
        CHECK(b.volt(0) == 0 && a.val("SID card") == 0);
        bad += b.bad;
    }
    // ---- S6 rows, configs, resets and refusals in any order, with every pair of chips
    {
        uint32_t x = 1;
        auto rnd = [&x](int n) { x = x * 1103515245u + 12345u; return (int)((x >> 16) % (uint32_t)n); };
        const char *const keys[] = { "SID card", "Stereo addresses", "Socket volume", "SID address", "SID clock", "DigiBlaster", "System Mode", "SIDKick mode" };
        for (int k1 : { SIDT_NONE, SIDT_6581, SIDT_8580, SIDT_FPGASID, SIDT_KICK_PICO }) {
            for (int k2 : { SIDT_NONE, SIDT_6581, SIDT_8580 }) {
                FakeFs fs; Board b; b.chip[0].kind = k1; b.chip[1].kind = k2;
                App a(fs, b);
                CHECK(a.boot());
                char msg[160];
                for (int i = 0; i < 300; i++) {
                    const int w = rnd(12);
                    b.refuse_from = rnd(5) ? -1 : b.calls + rnd(3); b.refuse_n = 1 + rnd(5);
                    if (w < 8) {
                        const int ix = a.st->find(keys[rnd(8)]);
                        a.st->set(ix, rnd(a.st->item(ix).nvalues));
                        regset_apply_setting(&a.c, ix);
                    } else if (w < 10) {
                        fs.put_text("/usb0/x.cfg", cfg(std::string("SID card=") + c264_desc.settings[a.st->find("SID card")].values[rnd(6)] + "\nPad SID sockets=1 1\n"));
                        OpIn in = in_str("path", "/usb0/x.cfg");
                        OpResult r;
                        CHECK_EQ(ops_call(&a.c, "settings.load_file", &in, 1, &r), OPE_OK);
                    } else if (w == 10) {
                        CHECK_EQ(boot_cold_reset(&a.c, msg, sizeof(msg)), 0);
                    } else {
                        CHECK_EQ(boot_restart(&a.c, msg, sizeof(msg)), 0);
                    }
                    const int route = a.io.regs[0xB8], card = a.val("SID card");
                    CHECK(card >= 3 || (route == 0 && b.reg[1] == 0));
                    CHECK(card >= 3 ? a.io.regs[0xB4] == 0 : a.io.regs[0xB4] == card);                 // never the emulated SID beside a chip
                    CHECK(!(route & 3) || (b.reg[1] & route & 3));
                    CHECK((ops_state(&a.c, "c264.sid_two") != 0) == ((route & 4) != 0) && (ops_state(&a.c, "c264.sid_one") != 0) == !(route & 4));
                    const int two = a.val("Stereo addresses");                                          // the row on the screen is what the decoder has
                    CHECK_EQ(a.io.regs[0xB5], route & 4 ? (two & 2 ? 3 : 1) : a.val("SID address"));
                    CHECK(!(route & 4) || ((route & 16) != 0) == ((two & 1) != 0));
                    CHECK(!(route & 4) || (route & 8 ? (b.reg[2] & 2) && b.reg[1] == 1 : b.reg[1] == 3));
                }
                b.refuse_from = -1;
                a.row("SID card", 0);
                CHECK(b.volt(0) == 0 && b.volt(1) == 0 && b.reg[1] == 0 && b.lock == (sid_sockets_kick() ? 1 : 0));
                bad += b.bad;
            }
        }
    }
    {   // S11 what the rows say
        FakeFs fs; Board b; b.chip[0].kind = SIDT_KICK_PICO;
        App a(fs, b);
        CHECK(a.boot());
        a.row("SID card", 5);
        CHECK_STR(a.plays(), "Both SIDs of the SIDKick Pico");
        CHECK(a.io.regs[0xB8] == 13 && b.reg[2] == 2);
        CHECK(ops_state(&a.c, "c264.sid_two") && !ops_state(&a.c, "c264.sid_one") && a.io.regs[0xB5] == 1);     // SID address says "$FD40 and $FE80": not shown, not used
        a.row("Stereo addresses", 1);
        CHECK(a.io.regs[0xB8] == 29 && a.io.regs[0xB5] == 1);
        a.row("Stereo addresses", 2);
        CHECK(a.io.regs[0xB8] == 13 && a.io.regs[0xB5] == 3);
        a.row("SID card", 4);
        CHECK_STR(a.plays(), "Nothing: no SID in socket 2");
        CHECK(ops_state(&a.c, "c264.sid_nodac") && ops_state(&a.c, "c264.sid_sock") && !ops_state(&a.c, "c264.sid_two") && ops_state(&a.c, "c264.sid_one") && a.io.regs[0xB5] == 0);
        a.row("SID card", 0);
        b.refuse_from = b.calls; b.refuse_n = 3;
        a.row("SID card", 3);
        CHECK_STR(a.plays(), "Nothing: the board gave the socket no supply");
        CHECK(a.io.regs[0xB8] == 0 && b.reg[1] == 0);
        a.row("SID card", 3);
        CHECK_STR(a.plays(), "SIDKick Pico in socket 1");
        CHECK_STR(t_rec.states[0].get(0), "SIDKick Pico, 8580");
        CHECK_STR(t_rec.states[1].get(0), "None (FF FF FF FF FF FF)");
        Board e; e.stuck_at = 0; lib_new(&e, 0); sid_sockets_start(true);
        CHECK_STR(t_rec.states[0].get(0), "Not detected: bus did not answer");
        CHECK(!sid_sockets_checked());
        // T371: a socket without a named chip says what was read, a detection that did not run why
        Board u; u.chip[0].kind = SIDT_KICK_PICO; u.bad_read = 0; lib_new(&u, 0); sid_sockets_start(true);
        CHECK_STR(t_rec.states[0].get(0), "SIDKick Pico, 8580");
        int hit = 0;
        for (int n = 0; n < 60 && !hit; n++) {                                                        // one of its six bytes is another one: no name, the six bytes stand in the row
            Board w; w.chip[0].kind = SIDT_KICK_PICO; w.bad_read = n; w.bad_val = 0xE3; lib_new(&w, 0); sid_sockets_start(true);
            hit = !strcmp(t_rec.states[0].get(0), "None (53 4B 10 E3 03 0F)");
        }
        CHECK(hit);
        Board f; f.refuse_from = 0; f.refuse_n = 3; lib_new(&f, 0); sid_sockets_start(true);
        CHECK_STR(t_rec.states[1].get(0), "Not detected: supply refused");
        CoreCtx run; memset(&run, 0, sizeof(run)); run.started = true;
        Board g; lib_new(&g, &run); sid_sockets_start(true);
        CHECK_STR(t_rec.states[0].get(0), "Not detected: machine was running");
        bad += b.bad;
    }
    // ================ T371 §10: the SIDKick's mode
    {   // M1 the library: nothing written for "as in the chip", each mode applied and nothing written twice, the old byte back after another mode, no other chip gets a byte
        Board b; b.chip[0].kind = SIDT_KICK_PICO; b.chip[1].kind = SIDT_8580;
        lib_new(&b, 0); sid_sockets_start(true);
        CHECK(sid_sockets_use(3, SID_VOL_0DB, true, false) == 3);
        Chip &k = b.chip[0];
        const int other = b.chip[1].writes;
        int n = b.seqs;
        sid_sockets_kick_mode(3, -1);
        CHECK(b.seqs == n && k.stores == 0 && k.applied == 1);
        for (int m : { 0, 1, 2 }) {
            sid_sockets_kick_mode(3, m);
            CHECK(k.applied == m && k.flash[0] == 1 && !k.conf && b.reg[2] == 0 && b.lock == 1);
            n = b.seqs;
            sid_sockets_kick_mode(3, m);                                                       // a volume step
            CHECK_EQ(b.seqs, n);
        }
        sid_sockets_kick_mode(3, -1);
        CHECK(k.applied == 1 && b.chip[1].writes == other);
        n = b.seqs;
        sid_sockets_kick_mode(3, -1);
        sid_sockets_kick_mode(2, 0);                                                           // the SIDKick does not play
        CHECK(b.seqs == n && b.chip[1].writes == other);
        CHECK_STR(t_rec.states[0].get(0), "SIDKick Pico, 8580");
        // the split of the address line (M2's ctrl) is as before after the sequence; a sequence that does not end changes neither type nor supply
        sid_sockets_use(1, SID_VOL_0DB, true, true);
        CHECK_EQ(b.reg[2], 2);
        sid_sockets_kick_mode(1, 0);
        CHECK(b.reg[2] == 2 && k.applied == 0);
        b.stuck_at = b.seqs + 2;
        sid_sockets_kick_mode(1, 2);
        CHECK(b.reg[2] == 2 && sid_sockets_type(0) == SIDT_KICK_PICO && b.volt(0) == 9 && b.reg[1] == 1);
        bad += b.bad;
    }
    {   // M3, M4 the application: written after the start and after a reset, kept over Off and on, stored; the state row names it
        FakeFs fs; fs.put_text(CFG, cfg("SID card=Socket 1\nSIDKick mode=6581\n"));
        {
            Board b; b.chip[0].kind = SIDT_KICK_PICO; App a(fs, b);
            Chip &k = b.chip[0];
            CHECK(a.boot());
            CHECK(k.applied == 0 && k.flash[0] == 1 && ops_state(&a.c, "c264.sid_kick"));
            CHECK_STR(t_rec.states[0].get(0), "SIDKick Pico, 6581");
            char msg[160];
            CHECK_EQ(boot_cold_reset(&a.c, msg, sizeof(msg)), 0);
            CHECK_EQ(k.applied, 0);
            int n = b.seqs;
            a.row("Socket volume", SID_VOL_0DB + 1);
            CHECK_EQ(b.seqs, n);
            a.row("SID card", 0);
            CHECK(b.lock == 1 && b.reg[1] == 0);
            a.row("SID card", 3);
            CHECK(b.lock == 1 && k.applied == 0);
            a.row("SIDKick mode", 3);
            CHECK_EQ(k.applied, 2);
            a.row("SIDKick mode", 0);
            CHECK_EQ(k.applied, 1);
            a.row("SIDKick mode", 2);
            CHECK_EQ(k.applied, 1);
            a.row("SIDKick mode", 1);
            bad += b.bad;
        }
        Board b; b.chip[0].kind = SIDT_KICK_PICO; App a(fs, b);
        CHECK(a.boot());
        CHECK(a.val("SIDKick mode") == 1 && b.chip[0].applied == 0);
        bad += b.bad;
    }
    for (int k : { SIDT_NONE, SIDT_8580, SIDT_FPGASID }) {   // M3 no row and no byte without a SIDKick
        FakeFs fs; fs.put_text(CFG, cfg("SID card=Socket 1\nSIDKick mode=6581\n"));
        Board b; b.chip[0].kind = k; App a(fs, b);
        CHECK(a.boot());
        CHECK(ops_state(&a.c, "c264.sid_kick") == 0 && b.reg[2] == 0 && b.chip[0].stores == 0);
        const int n = b.seqs;
        a.row("SIDKick mode", 2);
        CHECK_EQ(b.seqs, n);
        bad += b.bad;
    }
    CHECK_EQ(bad, 0);
    DONE("test_sid_sockets");
}
