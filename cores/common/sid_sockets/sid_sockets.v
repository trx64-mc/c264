// SPDX-License-Identifier: GPL-3.0-or-later
// The two SID sockets of the C64 Ultimate and the Ultimate 64 Elite II as a bus of their own, for any core. The bus cycle is the socket cycle of TRX64 Ultimate's
// slot_port.v (port ticks and transceiver order, measured on the board in its T37); what differs: the cycles are not the machine's. The module makes the SID clock (PHI2 on
// the port, `inc` / 2^24 of clk) and runs one access per SID cycle; the machine waits (wait_o) until a read has its byte or a place for a further access is free.
//   machine side (clk)   req for one clock with the sockets (b0 socket 1, b1 socket 2), the level of SLOT_SID_ADDR (second SID of a dual chip), we, register, data. A read of
//                        both sockets goes to socket 1 alone (two chips never drive D). A socket that is not enabled takes nothing, a read of it gives $FF without a wait.
//   detection (ctrl b0)  the port's RESET is released, the machine's accesses are ignored, and the application runs sequences of up to 16 accesses in consecutive SID
//                        cycles: the 6581 / 8580 test counts cycles between its accesses.
//   registers (cpu_clk)  0 ident $53   1 en b1:0   2 ctrl b0 detection, b1 split (SLOT_SID_ADDR idles high and follows req_a)   3 seq W the last index, starts; R b7 busy
//                        4 ptr   5 op b7 read, b5 socket, b4:0 register   6 data W stores op and data at ptr, ptr + 1; R the byte read at ptr
//                        ($A5 until a read has stored one: the detection takes the same value everywhere for no chip, never for a 6581, which would get 12 V)
//                        8-B gains socket 1 right, left, socket 2 right, left ($80 = 0 dB), as mixer bytes 4-7 of the firmware
// After power on and cpu_rst nothing is enabled, the bus is released, both selects are high and the gains are 0. The supply of a socket is not here: board.sid_socket.
`timescale 1ns / 1ps
module sid_sockets (
    input  wire        clk,                 // 28 to 34 MHz
    input  wire        rst,                 // the machine's reset
    input  wire        held,                // the machine's pause: PHI2 rests low
    input  wire [23:0] inc,                 // SID clock / clk x 2^24, at most 1/30
    input  wire        req,
    input  wire [1:0]  req_sel,
    input  wire        req_a,
    input  wire        req_we,
    input  wire [4:0]  req_reg,
    input  wire [7:0]  req_d,
    output wire        wait_o,
    output reg  [7:0]  rd_data = 8'hFF,     // the last read, valid when wait_o has fallen
    output wire        active,              // a socket is enabled (clk)
    // the application's bus
    input  wire        cpu_clk,
    input  wire        cpu_rst,
    input  wire        cw_we,
    input  wire [3:0]  cw_addr,
    input  wire [7:0]  cw_wdata,
    output reg  [7:0]  cw_rdata,
    output wire [31:0] gains,
    // the port
    output reg         p_phi2 = 1'b0,
    output reg  [15:0] p_addr = 16'hFFFF,
    output reg         p_ahi_t = 1'b1,
    output reg         p_rw = 1'b1,
    output reg         p_aoen = 1'b1,
    output reg  [7:0]  p_d_o = 8'hFF,
    output reg         p_d_t = 1'b1,
    input  wire [7:0]  p_d_i,
    output reg         p_ddir = 1'b1,       // 1: FPGA to the port
    output reg         p_doen = 1'b1,
    output reg         p_sid1 = 1'b1,
    output reg         p_sid2 = 1'b1,
    output reg         p_sid_a = 1'b0,
    output reg         p_rst_o = 1'b0       // 1: the port's RESET is pulled low
);
    // ---- the application's registers and the sequence
    reg [1:0]  en_r = 2'b00, ctrl_r = 2'b00;
    reg [3:0]  ptr = 4'd0, last_r = 4'd0;
    reg [7:0]  op_r = 8'd0;
    reg [31:0] gain_r = 32'd0;
    reg        go_t = 1'b0;
    reg        done_t = 1'b0;               // clk
    (* ASYNC_REG = "TRUE" *) reg [1:0] dn_s = 2'b00;
    (* ram_style = "distributed" *) reg [14:0] seq_m [0:15];     // {read, socket, register, data}
    // The bytes read, 16 x 8: a vector and not an array, so it is flip-flops with a start value. As distributed RAM it was missing in the built netlist and every read gave 00
    // (Jondalar/TRX64U-MultiCore#543). DONT_TOUCH holds through place and route; mono/build_mono.tcl checks the cells after synthesis.
    (* DONT_TOUCH = "TRUE" *) reg [127:0] res_m = {16{8'hA5}};
    wire busy = go_t ^ dn_s[1];
    assign gains = gain_r;
    always @(posedge cpu_clk) begin
        dn_s <= {dn_s[0], done_t};
        if (cw_we && cw_addr == 4'h6) seq_m[ptr] <= {op_r[7], op_r[5], op_r[4:0], cw_wdata};
        if (cpu_rst) begin
            en_r <= 2'b00; ctrl_r <= 2'b00; gain_r <= 32'd0;
        end else if (cw_we) begin
            case (cw_addr)
                4'h1: en_r <= cw_wdata[1:0];
                4'h2: ctrl_r <= cw_wdata[1:0];
                4'h3: if (!busy && ctrl_r[0]) begin last_r <= cw_wdata[3:0]; go_t <= ~go_t; end
                4'h4: ptr <= cw_wdata[3:0];
                4'h5: op_r <= cw_wdata;
                4'h6: ptr <= ptr + 4'd1;
                4'h8: gain_r[7:0]   <= cw_wdata;
                4'h9: gain_r[15:8]  <= cw_wdata;
                4'hA: gain_r[23:16] <= cw_wdata;
                4'hB: gain_r[31:24] <= cw_wdata;
                default: ;
            endcase
        end
    end
    always @* begin
        case (cw_addr)
            4'h0: cw_rdata = 8'h53;
            4'h1: cw_rdata = {6'd0, en_r};
            4'h2: cw_rdata = {6'd0, ctrl_r};
            4'h3: cw_rdata = {busy, 7'd0};
            4'h4: cw_rdata = {4'd0, ptr};
            4'h5: cw_rdata = op_r;
            4'h6: cw_rdata = res_m[{ptr, 3'd0} +: 8];
            4'h8: cw_rdata = gain_r[7:0];
            4'h9: cw_rdata = gain_r[15:8];
            4'hA: cw_rdata = gain_r[23:16];
            4'hB: cw_rdata = gain_r[31:24];
            default: cw_rdata = 8'h00;
        endcase
    end

    // ---- into clk
    (* ASYNC_REG = "TRUE" *) reg [3:0] c1 = 4'd0, c2 = 4'd0, c3 = 4'd0;
    reg [3:0]  cq = 4'd0;                   // {split, detection, en}, taken when two samples of the second and third stage agree
    (* ASYNC_REG = "TRUE" *) reg [2:0] go_s = 3'b000;
    always @(posedge clk) begin
        c1 <= {ctrl_r[1], ctrl_r[0], en_r};
        c2 <= c1;
        c3 <= c2;
        if (c2 == c3) cq <= c3;
        go_s <= {go_s[1:0], go_t};
    end
    wire [1:0] en    = cq[1:0];
    wire       det   = cq[2];
    wire       split = cq[3];
    assign active = |en;

    // ---- two accesses of the machine: a0 is the next on the bus, a1 waits behind it
    reg        a0_v = 1'b0, a1_v = 1'b0, rd_busy = 1'b0;
    reg [16:0] a0 = 17'd0, a1 = 17'd0;      // {sel, a, we, register, data}
    wire [1:0] s_en  = req_sel & en & {2{~det}};
    wire [1:0] s_one = req_we ? s_en : (s_en[0] ? 2'b01 : s_en);
    wire       take  = req & (s_one != 2'b00) & ~rst;
    wire [16:0] a_in = {s_one, req_a, req_we, req_reg, req_d};
    assign wait_o = a1_v | rd_busy;

    // ---- the application's sequence
    reg        sq = 1'b0;
    reg [3:0]  sq_i = 4'd0;
    wire [14:0] sq_e = seq_m[sq_i];

    // ---- the SID's clock and the cycle
    reg [23:0] acc = 24'd0;
    wire [24:0] sum = {1'b0, acc} + {1'b0, inc};
    reg [4:0]  tk = 5'd0;                   // 0 rest, 1.. the tick of the cycle, as slot_port's
    wire       run = active | det | a0_v | a1_v;
    wire       parked = held & ~a0_v & ~a1_v & ~det;
    reg  [1:0] h_s = 2'b00;
    reg        h_a = 1'b0, h_rd = 1'b0, h_wr = 1'b0, h_sq = 1'b0;
    reg  [4:0] h_r = 5'd0;
    reg  [7:0] h_d = 8'd0;
    wire       hit = h_s != 2'b00;
    wire       begin_c = sum[24] & run & ~parked & (tk == 5'd0);
    wire       end_rd = (tk == 5'd15) & h_rd;
    always @(posedge clk) begin
        acc <= sum[23:0];
        if (begin_c) tk <= 5'd1;
        else if (tk != 5'd0) tk <= (tk == 5'd20) ? 5'd0 : tk + 5'd1;
        // the access of this cycle is chosen with the tick that starts it
        if (begin_c) begin
            h_s <= 2'b00; h_rd <= 1'b0; h_wr <= 1'b0; h_sq <= 1'b0;
            if (sq) begin
                h_s <= sq_e[13] ? 2'b10 : 2'b01; h_a <= 1'b0; h_rd <= sq_e[14]; h_wr <= ~sq_e[14]; h_r <= sq_e[12:8]; h_d <= sq_e[7:0]; h_sq <= 1'b1;
            end else if (a0_v) begin
                h_s <= a0[16:15]; h_a <= a0[14]; h_wr <= a0[13]; h_rd <= ~a0[13]; h_r <= a0[12:8]; h_d <= a0[7:0];
            end
        end else if (tk == 5'd18) begin
            h_s <= 2'b00; h_rd <= 1'b0; h_wr <= 1'b0;
        end
        // the sequence
        if (go_s[2] ^ go_s[1]) begin sq <= 1'b1; sq_i <= 4'd0; end
        if (h_sq & end_rd) res_m[{sq_i, 3'd0} +: 8] <= p_d_i;
        if (h_sq & (tk == 5'd19)) begin
            h_sq <= 1'b0;
            if (sq_i == last_r) begin sq <= 1'b0; done_t <= go_s[2]; end
            else sq_i <= sq_i + 4'd1;
        end
        // the machine's accesses
        if (end_rd & ~h_sq) begin rd_data <= p_d_i; rd_busy <= 1'b0; end
        if (begin_c & ~sq & a0_v) begin
            a0 <= a1; a0_v <= a1_v; a1_v <= 1'b0;
            if (take & ~a1_v) begin a0 <= a_in; a0_v <= 1'b1; end
            else if (take) begin a1 <= a_in; a1_v <= 1'b1; end
        end else if (take) begin
            if (~a0_v) begin a0 <= a_in; a0_v <= 1'b1; end
            else begin a1 <= a_in; a1_v <= 1'b1; end
        end
        if (take & ~req_we) rd_busy <= 1'b1;
        if (req & ~req_we & (s_one == 2'b00)) rd_data <= 8'hFF;
        if (rst) begin a0_v <= 1'b0; a1_v <= 1'b0; rd_busy <= 1'b0; end
    end

    // ---- the pins: slot_port's schedule (port tick = tk + 1): PHI2 2-17, address and R/W 2-18, select 3-17, a read's OE 3-17, a write's data and OE 3-18
    wire win = hit & (tk >= 5'd1) & (tk <= 5'd17);
    always @(posedge clk) begin
        p_phi2  <= (tk >= 5'd1) & (tk <= 5'd16);
        p_aoen  <= ~win;
        p_ahi_t <= ~win;
        p_rw    <= ~(win & h_wr);
        p_sid1  <= ~(h_s[0] & (tk >= 5'd2) & (tk <= 5'd16));
        p_sid2  <= ~(h_s[1] & (tk >= 5'd2) & (tk <= 5'd16));
        p_doen  <= ~(hit & (tk >= 5'd2) & ((tk <= 5'd16) | ((tk == 5'd17) & h_wr)));
        p_d_t   <= ~(h_wr & (tk >= 5'd2) & (tk <= 5'd17));
        if (win) p_addr <= {11'b1101_0100_00_0, h_r} | {10'd0, h_a, 5'd0};
        if (tk == 5'd1) p_d_o <= h_d;
        p_sid_a <= split & (~win | h_a);
        if (tk == 5'd1) p_ddir <= ~h_rd;                        // turns only while OE is off
        else if (tk == 5'd19) p_ddir <= 1'b1;
    end

    // ---- the port's RESET: the machine's reset and 32 us more; 32 us when a socket is switched on or off, so a chip starts silent. Released for the detection
    reg [10:0] rcnt = 11'd2047;
    reg [1:0]  en_q = 2'b00;
    reg        det_q = 1'b0;
    always @(posedge clk) begin
        en_q <= en;
        det_q <= det;
        if (rst | (en != en_q) | (det_q & ~det)) rcnt <= 11'd2047;
        else if (rcnt != 11'd0) rcnt <= rcnt - 11'd1;
        p_rst_o <= rcnt[10] & ~det;
    end
endmodule
