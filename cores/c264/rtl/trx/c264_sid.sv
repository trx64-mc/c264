// SPDX-License-Identifier: GPL-3.0-or-later
// T369: a SID card for the 264 series: one SID (reDIP-SID, Dag Lem, CERN-OHL-S v2: vendor/icepi/c64_redip_sid, unchanged) and the DAC of the DigiBlaster.
// The behaviour is the cards' (ReSeed / Synergy SIDcard: SukkoPera/ReSeed gal/ReSeed.pld and ReSeed.net; NST's Audio Extension, manual V1.3.0):
//   address   amask b0 $FD40-$FD5F, b1 $FE80-$FE9F (read and write), b2 $D400-$D41F (write only: the RAM takes the write as well, a read is the RAM's or the ROM's)
//   clock     clk64 0: the TED's MUX halved (TED clock / 32: 886.7 kHz PAL, 894.9 kHz NTSC); 1: the C64's 985.2 kHz (PAL) or 1022.7 kHz (NTSC)
//   DAC       digi 1: register $1E (8 bit unsigned, $80 = 0) on the SID's EXT IN, so the filter and the master volume act on it
// A CPU access is taken at the falling edge of MUX (strobe) and goes into the next pass of the SID's pipeline. A write the pipeline has not taken yet is kept against
// a read. The paddle inputs are not connected: $19 and $1A read $FF. chip 0: the SID and the DAC are held in reset, nothing answers on the bus.
// Written for this project.
`timescale 1ns / 1ps
module c264_sid (
    input  wire               clk,          // sys_clk, 31.527778 MHz
    input  wire               ted_en,       // the TED clock enable (none in the pause)
    input  wire               held,         // the pause
    input  wire               rst,          // the machine's reset
    input  wire               ntsc,
    input  wire [1:0]         chip,         // 0 off, 1 6581, 2 8580
    input  wire [2:0]         amask,
    input  wire               clk64,
    input  wire               digi,
    input  wire [15:0]        a,
    input  wire               rnw,
    input  wire               aec,          // the CPU drives the bus
    input  wire               strobe,       // one clock per half cycle: MUX fell, address and write data are valid
    input  wire [7:0]         din,
    output wire [7:0]         dout,         // $FF when the card does not answer (the bus is a wired AND)
    output wire               on,
    output wire signed [19:0] audio
);
    localparam integer NS = 2;              // the pipeline's smallest size; the second SID stays silent and unaddressed
    assign on = (chip != 2'd0);
    wire res   = rst | ~on;
    wire m8580 = chip[1];

    // ---- the address decoder
    wire hit_io = (amask[0] & (a[15:5] == 11'b1111_1101_010))       // $FD40-$FD5F
                | (amask[1] & (a[15:5] == 11'b1111_1110_100));      // $FE80-$FE9F
    wire hit_64 = amask[2] & (a[15:5] == 11'b1101_0100_000);        // $D400-$D41F
    wire rd_sel = on & aec & rnw & hit_io;
    wire wr_sel = on & aec & ~rnw & (hit_io | hit_64);

    // ---- the SID's clock: one pass per cycle, never a new one inside the last (22 clocks). The divider takes the TED's phase at every access slot (strobe, every 16 TED clocks):
    // it is 8 or 24 after it, so the tick of the 'Plus/4' clock (div 31) comes 7 TED clocks after every second slot, one tick in 32 TED clocks as before, and the same time after a reset.
    // The C64's clock is not tied to the TED; its phase is set once, at the first slot after the card was reset.
    reg  [4:0]  div = 5'd0;
    reg  [23:0] acc = 24'd0;
    wire [23:0] inc = ntsc ? 24'd544235 : 24'd524288;               // 1,022,727 Hz and 985,243 Hz of 31,527,778 Hz, x 2^24
    wire [24:0] sum = {1'b0, acc} + {1'b0, inc};
    reg         start = 1'b0, aligned = 1'b0;
    sid::cycle_t vcycle;
    wire tick = clk64 ? (sum[24] & ~held) : (ted_en & (div == 5'd31));
    always @(posedge clk) begin
        if (ted_en) div <= strobe ? {div[4], 4'd8} : div + 5'd1;
        if (res) aligned <= 1'b0;
        else if (strobe) aligned <= 1'b1;
        if (strobe & ~aligned & ~res) acc <= 24'd0;
        else if (!held) acc <= sum[23:0];
        start <= tick & ~start & (vcycle == 6'd0);
    end
    wire take = tick & ~start & (vcycle == 6'd0);

    // ---- the CPU's access, for the next pass
    reg        pend = 1'b0, pend_we = 1'b0;
    reg  [4:0] pend_reg = 5'd0;
    reg  [7:0] pend_d = 8'd0;
    reg        op_valid = 1'b0, op_we = 1'b0;
    reg  [4:0] op_reg = 5'd0;
    reg  [7:0] op_data = 8'd0;
    reg  [7:0] dac = 8'h80;
    wire [NS*8-1:0] osc3, env3, dbus;
    wire [7:0] rval = (a[4:0] == 5'h19 || a[4:0] == 5'h1A) ? 8'hFF :
                      (a[4:0] == 5'h1B) ? osc3[7:0] :
                      (a[4:0] == 5'h1C) ? env3[7:0] : dbus[7:0];
    assign dout = rd_sel ? rval : 8'hFF;
    always @(posedge clk) begin
        if (take) begin
            op_valid <= pend; op_we <= pend_we; op_reg <= pend_reg; op_data <= pend_d;
            pend <= 1'b0;
        end
        if (strobe & (wr_sel | (rd_sel & (~pend | ~pend_we | take)))) begin
            pend <= 1'b1; pend_we <= wr_sel; pend_reg <= a[4:0]; pend_d <= wr_sel ? din : rval;
        end
        if (res) pend <= 1'b0;
        if (res | ~digi) dac <= 8'h80;
        else if (strobe & wr_sel & (a[4:0] == 5'h1E)) dac <= din;
    end

    // ---- EXT IN: the DAC's full swing is that of three voices (reSID's scale of the 8580's EXT IN: sample << 4, times 3)
    wire signed [7:0]  dac_s = {~dac[7], dac[6:0]};
    wire signed [9:0]  dac_3 = {{2{dac_s[7]}}, dac_s} + {dac_s[7], dac_s, 1'b0};
    wire signed [21:0] ext   = {dac_3, 12'd0};

    wire [NS*20-1:0] audio_o;
    assign audio = audio_o[19:0];
    // both SIDs have the chip chosen; the 6581's filter curve is the block's default (base 245, offset -780), its voices have the DC of the volume samples
    sid_core #(.NS(NS), .LEGACY_FC(1), .VARIANT_B(0)) core (
        .clk(clk), .start(start), .res(res),
        .op_valid(op_valid), .op_we(op_we), .op_all(1'b0), .op_sid(3'd0), .op_reg(op_reg), .op_data(op_data), .op_rdata(op_data),
        .model({NS{m8580}}), .variant(2'b00), .res_hi({NS{m8580}}), .digi({NS{m8580 ? 2'd0 : 2'd3}}),
        .fc_base({NS{9'd245}}), .fc_offset({NS{-11'sd780}}), .fc_sel(4'd0), .bypass(2'b00), .ext_in({22'd0, ext}),
        .voice_cycle(vcycle), .tick_ms(), .audio_o(audio_o), .audio_valid_o(), .osc3(osc3), .env3(env3), .dbus_value(dbus),
        .lv_addr(5'd0), .lv_data()
    );
endmodule
