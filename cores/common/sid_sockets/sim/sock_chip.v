// SPDX-License-Identifier: GPL-3.0-or-later
// A chip in a SID socket, as far as the bus, the detection and the machine see it. kind: 0 empty, 1 6581, 2 8580, 3 SIDKick pico (its version bytes; its voice 3 like a 6581's).
// A write is taken when select or PHI2 ends, a read answers TACC after select. OSC3 of voice 3's saw: the oscillator moves with every PHI2, the 8580 shows it one cycle later.
// This is the published 6502 test's rule: STA $D412 (saw on), LDA $D41B, the read four cycles after the write, gives 1 on a 6581 and 0 on an 8580.
`timescale 1ns / 1ps
module sock_chip #(parameter TACC = 300) (
    input  wire [3:0] kind,
    input  wire       phi2, cs_n, rw, rst_n, a5,
    input  wire [4:0] a,
    input  wire [7:0] d_i,
    output wire [7:0] d_o,
    output wire       drive
);
    reg [7:0] r [0:63];
    integer i, nwr = 0, nrd = 0;
    reg [23:0] acc = 24'd0, acc_q = 24'd0;
    wire sel = (kind != 0) & phi2 & ~cs_n;
    reg  late = 1'b0;
    always @(sel) if (sel) late <= #(TACC) 1'b1; else late <= 1'b0;
    assign drive = sel & rw;
    reg [7:0] kick;
    always @* case (r[30])
        8'hE0: kick = 8'h53; 8'hE1: kick = 8'h4B; 8'hE2: kick = 8'h10; 8'hE3: kick = 8'h09; 8'hE4: kick = 8'h03; 8'hE5: kick = 8'h0F; default: kick = 8'h00;
    endcase
    wire [7:0] osc3 = (kind == 2) ? acc_q[23:16] : acc[23:16];
    wire [7:0] val = (a == 5'h1B) ? osc3 : (a == 5'h1D && kind == 3 && r[31] == 8'hFF) ? kick : r[{1'b0, a}];
    assign d_o = late ? val : 8'hxx;
    reg w = 1'b0; reg [4:0] wa; reg [7:0] wd; reg wa5; reg rd = 1'b0;
    always @(posedge phi2) begin
        acc_q <= acc;
        if (!r[18][3]) acc <= acc + {8'd0, r[15], r[14]};
    end
    always @(sel or a or d_i or rw or a5) if (sel) begin w = ~rw; rd = rw; wa = a; wd = d_i; wa5 = a5; end
    always @(negedge sel) begin
        if (w) begin
            r[{wa5, wa}] = wd; nwr = nwr + 1;
            if (!wa5 && wa == 5'h12 && wd[3]) begin acc = 24'd0; acc_q = 24'd0; end
        end
        if (rd) nrd = nrd + 1;
        w = 1'b0; rd = 1'b0;
    end
    always @(negedge rst_n) for (i = 0; i < 64; i = i + 1) r[i] = 8'h00;
    initial for (i = 0; i < 64; i = i + 1) r[i] = 8'h5A;
endmodule

// The port between the gateware's pins and the two sockets: the data transceiver (DIR 1 = to the port, OE low = on), the pull-up, and the watch over it: nobody drives against
// somebody else, DIR turns only while OE is off, a select lies inside PHI2 with a standing address behind an open buffer.
module sock_port (
    input  wire        clk,
    input  wire        phi2, ahi_t, rw, aoen, d_t, ddir, doen, sid1, sid2, sid_a,
    input  wire [15:0] addr,
    input  wire [7:0]  d_o,
    output wire [7:0]  d_i,
    output wire [7:0]  bus,
    input  wire [7:0]  c1_d, c2_d,
    input  wire        c1_drv, c2_drv
);
    integer errs = 0;
    wire to_port = ~doen & ddir;
    assign bus = to_port ? (d_t ? 8'hFF : d_o) : c1_drv ? c1_d : c2_drv ? c2_d : 8'hFF;
    assign d_i = (~doen & ~ddir) ? bus : d_t ? 8'hFF : d_o;
    reg ddir_q = 1'b1, doen_q = 1'b1, s_q = 1'b1; reg [16:0] a_q; reg rw_q = 1'b1, aoen_q = 1'b1, phi2_q = 1'b0;
    wire s = sid1 & sid2;
    task err(input [8*60-1:0] w); begin errs = errs + 1; if (errs < 10) $display("FAIL port: %0s at %0t", w, $time); end endtask
    always @(posedge clk) begin
        ddir_q <= ddir; doen_q <= doen; s_q <= s; a_q <= {sid_a, addr}; rw_q <= rw; aoen_q <= aoen; phi2_q <= phi2;
        if (to_port & (c1_drv | c2_drv)) err("the gateware and a chip drive D");
        if (c1_drv & c2_drv) err("both chips drive D");
        if (~d_t & ~ddir) err("the FPGA drives against the transceiver");
        if (ddir != ddir_q && (~doen | ~doen_q)) err("DIR turns with OE on");
        if (~s & s_q & (aoen_q | aoen | ({sid_a, addr} != a_q) | (rw != rw_q))) err("select before the address stands");
        if (~s & ~s_q & (aoen | ahi_t | ({sid_a, addr} != a_q) | (rw != rw_q))) err("the address moves under a select");
        if (s & ~s_q & (aoen | ({sid_a, addr} != a_q) | (rw != rw_q))) err("no hold after a select");
        if (~s & ~phi2) err("select outside PHI2");
        if (~s & rw & (doen_q | doen) & ~s_q) err("a read without the data buffer");
    end
endmodule
