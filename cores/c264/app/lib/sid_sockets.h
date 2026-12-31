// SPDX-License-Identifier: GPL-3.0-or-later
// The SID chips in the board's two sockets, for any core whose gateware has cores/common/sid_sockets/sid_sockets.v (the TOML A's block sid_sockets) and the port lock
// (block port_lock): what is in them, their supply, their enables and their level. Nothing of a machine is in here. Sockets are 0 and 1, masks b0 and b1.
// After trx64u's u64cfg.cc and sid_decide.h (TRX64-Ultimate, GPL-3.0-or-later).
#ifndef SID_SOCKETS_H
#define SID_SOCKETS_H

#include <stdint.h>
#include "svc_board.h"

enum { SIDT_NONE = 0, SIDT_6581, SIDT_8580, SIDT_FPGASID, SIDT_SWINSID, SIDT_ARMSID, SIDT_ARM2SID, SIDT_SIDFX, SIDT_DUKESTAH, SIDT_PDSID, SIDT_KICK, SIDT_KICK_PICO, SIDT_N };

// Once per start of the application, before the machine runs: both supplies off, then the detection with the supplies off (a SIDKick's configuration is read, never written), then the types are compared with the stored ones.
// Any failure (the supply could not be switched off, a bus sequence that does not end) leaves both types at None. A second call does nothing. A 6581 is asked for twice.
// keep: false in a start that did not read the stored settings (the fallback start, safe mode). Then nothing is known about earlier chips, every 6581 is a new one, and the types
// are not stored in this run: stored, they would make the chip a known one for a choice this start never saw.
void sid_sockets_start(bool keep);
int sid_sockets_type(int s);
const char *sid_sockets_type_name(int type);
bool sid_sockets_checked(void);                                      // the detection of this start ran to its end
// Is there a 6581 in one of these sockets (mask) that was not there at the last start? The first call of a start answers for the choice the settings hold, every later one is
// false: the person has the chip's name on the screen then. The core takes its row back to off when this is true (trx64u's rule), then calls sid_sockets_use, which stores the types (sid_sockets_start's keep).
bool sid_sockets_new_6581(unsigned mask);
// A chip with a second SID behind the socket's address line (SLOT_SID_ADDR).
bool sid_sockets_dual(int s);
// The sockets to play (mask), the level as an index of sid_vol_names, stereo (socket 1 left, socket 2 right) and the split of the address line. Sets the supplies, then the
// enables. Returns the mask that plays: a socket without a chip, or whose supply could not be set, is not in it.
unsigned sid_sockets_use(unsigned want, int vol, bool stereo, bool split);

// A SIDKick (pico or Teensy) is in a socket. Its port lock stays open.
bool sid_sockets_kick(void);
// The machine was reset: a SIDKick starts again with the mode of its flash, what was written is gone.
void sid_sockets_chip_reset(void);
// The SIDKicks in the sockets of `on` (mask) play `mode`: 0 6581, 1 8580, 2 8580 DigiBoost, -1 as in the chip (nothing is written, unless another mode was written since the chip's
// last reset: then the byte read at the start goes back). Call it after the machine's reset is released; it writes only what differs and then takes about 120 ms.
void sid_sockets_kick_mode(unsigned on, int mode);

// ---- the decisions, apart from the hardware (the unit test walks through all of them)
struct SidSupply { int state; bool shunt, caps; };
// used: the person plays this socket. 12 V (SID_SOCKET_ON_TYPE1) comes from type 6581 alone; None, an unknown type and an unused socket are off (nibble 0).
static inline SidSupply sid_supply(int type, bool used)
{
    SidSupply r = { SID_SOCKET_OFF, false, true };                      // caps true is bit 3 = 0
    if (!used || type <= SIDT_NONE || type >= SIDT_N) {
        return r;
    }
    r.state = type == SIDT_6581 ? SID_SOCKET_ON_TYPE1 : SID_SOCKET_ON;
    r.shunt = type == SIDT_6581;
    r.caps = type == SIDT_8580;
    return r;
}
// p: 32 bytes of one socket: p[0..15] the first OSC3 read of 16 rounds, p[16..31] the second. 2 = 8580, 1 = 6581, 0 = neither, or the rounds 1 to 15 do
// not all agree (round 0 starts from an unknown oscillator and is not looked at, as in trx64u).
static inline int sid_osc3_type(const uint8_t *p)
{
    int t = 0;
    if (p[17] == 2 && p[1] == 0) {
        t = 2;
    } else if (p[17] == 2 && p[1] == 1) {
        t = 1;
    }
    for (int i = 2; i < 16 && t; i++) {
        if (p[i] != p[1] || p[16 + i] != p[17]) {
            t = 0;
        }
    }
    return t;
}

#define SID_VOL_N 31
#define SID_VOL_0DB 24
extern const char *const sid_vol_names[SID_VOL_N];

#endif
