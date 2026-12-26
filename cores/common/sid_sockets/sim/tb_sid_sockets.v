// SPDX-License-Identifier: GPL-3.0-or-later
// sid_sockets.v against chip models: the bus cycle and its rates, the machine's queue, the split, the pause, the resets, and the detection's sequences.
`timescale 1ns / 1ps
module tb_sid_sockets;
    reg clk = 0, cpu_clk = 0, rst = 1, held = 0, cpu_rst = 1;
    always #15.859 clk = ~clk;                              // 31,527,778 Hz
    always #10 cpu_clk = ~cpu_clk;
    reg [23:0] inc = 24'd471859;
    reg req = 0, req_a = 0, req_we = 0; reg [1:0] req_sel = 0; reg [4:0] req_reg = 0; reg [7:0] req_d = 0;
    wire wait_o, active; wire [7:0] rd_data;
    reg cw_we = 0; reg [3:0] cw_addr = 0; reg [7:0] cw_wdata = 0; wire [7:0] cw_rdata; wire [31:0] gains;
    wire phi2, ahi_t, rw, aoen, d_t, ddir, doen, sid1, sid2, sid_a, rst_o; wire [15:0] addr; wire [7:0] d_o, d_i, bus;
    sid_sockets dut (.clk(clk), .rst(rst), .held(held), .inc(inc), .req(req), .req_sel(req_sel), .req_a(req_a), .req_we(req_we), .req_reg(req_reg), .req_d(req_d), .wait_o(wait_o),
        .rd_data(rd_data), .active(active), .cpu_clk(cpu_clk), .cpu_rst(cpu_rst), .cw_we(cw_we), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .gains(gains),
        .p_phi2(phi2), .p_addr(addr), .p_ahi_t(ahi_t), .p_rw(rw), .p_aoen(aoen), .p_d_o(d_o), .p_d_t(d_t), .p_d_i(d_i), .p_ddir(ddir), .p_doen(doen), .p_sid1(sid1), .p_sid2(sid2),
        .p_sid_a(sid_a), .p_rst_o(rst_o));
    reg [3:0] k1 = 0, k2 = 0;
    wire [7:0] q1, q2; wire v1, v2;
    sock_chip c1 (.kind(k1), .phi2(phi2), .cs_n(sid1), .rw(rw), .rst_n(~rst_o), .a5(sid_a), .a(addr[4:0]), .d_i(bus), .d_o(q1), .drive(v1));
    sock_chip c2 (.kind(k2), .phi2(phi2), .cs_n(sid2), .rw(rw), .rst_n(~rst_o), .a5(sid_a), .a(addr[4:0]), .d_i(bus), .d_o(q2), .drive(v2));
    sock_port port (.clk(clk), .phi2(phi2), .ahi_t(ahi_t), .rw(rw), .aoen(aoen), .d_t(d_t), .ddir(ddir), .doen(doen), .sid1(sid1), .sid2(sid2), .sid_a(sid_a), .addr(addr), .d_o(d_o),
        .d_i(d_i), .bus(bus), .c1_d(q1), .c2_d(q2), .c1_drv(v1), .c2_drv(v2));

    integer fails = 0;
    task check(input ok, input [8*90-1:0] w); begin if (ok) $display("ok   %0s", w); else begin $display("FAIL %0s", w); fails = fails + 1; end end endtask
    task cwr(input [3:0] a, input [7:0] d); begin @(posedge cpu_clk); #1 cw_addr = a; cw_wdata = d; cw_we = 1; @(posedge cpu_clk); #1 cw_we = 0; end endtask
    task crd(input [3:0] a, output [7:0] d); begin @(posedge cpu_clk); #1 cw_addr = a; #1 d = cw_rdata; end endtask
    // the machine: one access; the next one comes when it no longer waits, as the machine's clock does
    task mwr(input [1:0] s, input ra, input [4:0] r, input [7:0] d);
        begin while (wait_o) @(posedge clk); #1 req = 1; req_sel = s; req_a = ra; req_we = 1; req_reg = r; req_d = d; @(posedge clk); #1 req = 0; @(posedge clk); #1; end endtask
    task mrd(input [1:0] s, input ra, input [4:0] r, output [7:0] d);
        begin while (wait_o) @(posedge clk); #1 req = 1; req_sel = s; req_a = ra; req_we = 0; req_reg = r; @(posedge clk); #1 req = 0; @(posedge clk); #1 while (wait_o) @(posedge clk); #1 d = rd_data; end endtask

    // PHI2: its count, its shortest and longest halves
    integer np = 0; realtime t_r = 0, t_f = 0, hi_min = 1e9, hi_max = 0, lo_min = 1e9;
    always @(posedge phi2) begin np = np + 1; t_r = $realtime; if (t_f > 0 && t_r - t_f < lo_min) lo_min = t_r - t_f; end
    always @(negedge phi2) begin t_f = $realtime; if (t_f - t_r < hi_min) hi_min = t_f - t_r; if (t_f - t_r > hi_max) hi_max = t_f - t_r; end
    // the cycles between the saw's start and the two reads of OSC3
    integer n_saw = 0, gap [0:1], ng = 0;
    always @(posedge sid1) if (!rw && addr[4:0] == 5'h12 && bus == 8'h24) begin n_saw = np; ng = 0; end
                           else if (rw && addr[4:0] == 5'h1B && ng < 2) begin gap[ng] = np - n_saw; ng = ng + 1; end

    task rate(input [23:0] i, input integer lo, input integer hi, input [8*60-1:0] w);
        integer p; begin inc = i; #50000; p = np; #10000000; $display("     %0d cycles in 10 ms", np - p); check(np - p >= lo && np - p <= hi, w); end
    endtask
    // the application's sequence for OSC3 on socket s: the two bytes
    reg [7:0] o1, o2, b;
    task op(input [7:0] o, input [7:0] d); begin cwr(5, o); cwr(6, d); end endtask
    task run_seq(input [3:0] last); integer t; begin cwr(3, last); t = 0; crd(3, b); while (b[7] && t < 5000) begin crd(3, b); t = t + 1; end check(!b[7], "the sequence ends"); end endtask
    task osc3(input s);
        reg [7:0] z;
        begin
            z = {2'b00, s, 5'd0}; cwr(4, 0);
            op(z | 8'h12, 8'h48); op(z | 8'h0F, 8'h48); op(z | 8'h12, 8'h24); op(z | 8'h1F, 0); op(z | 8'h1F, 0); op(z | 8'h1F, 0); op(z | 8'h9B, 0);
            op(z | 8'h1F, 0); op(z | 8'h1F, 0); op(z | 8'h1F, 0); op(z | 8'h1F, 0); op(z | 8'h9B, 0);
            run_seq(11); cwr(4, 6); crd(6, o1); cwr(4, 11); crd(6, o2);
        end
    endtask
    task ver(input s, output [47:0] v);                      // the SIDKick's version bytes
        integer i; reg [7:0] z;
        begin
            z = {2'b00, s, 5'd0}; cwr(4, 0); op(z | 8'h1F, 8'hFF); run_seq(0);
            for (i = 0; i < 6; i = i + 1) begin cwr(4, 0); op(z | 8'h1E, 8'hE0 + i); op(z | 8'h9D, 0); run_seq(1); cwr(4, 1); crd(6, b); v = {v[39:0], b}; end
        end
    endtask

    reg rd_a = 1'b0; always @(negedge clk) if (!sid1 && rw) rd_a = sid_a;      // the split line while a read's select is low
    integer i, n, w0; reg [7:0] q; reg [47:0] v; reg ok; realtime t0;
    initial begin
        #200 cpu_rst = 0; rst = 0; #1000;
        crd(0, q); check(q == 8'h53, "ident");
        crd(1, q); check(q == 0 && !active && gains == 0, "after power on nothing is enabled");
        n = np; mwr(1, 0, 24, 8'h0F); mrd(3, 0, 27, q); #20000;
        check(q == 8'hFF && np == n && sid1 && sid2 && aoen && doen && d_t, "S1 nothing enabled: no clock, no cycle, a read is $FF at once");

        // ---- S5, S7 the detection's sequences, nothing enabled
        k1 = 1; k2 = 2; #60000;
        crd(2, q); cwr(2, 1); #2000; check(!rst_o, "S5 the detection releases RESET");
        for (i = 0; i < 16; i = i + 1) begin
            osc3(0); ok = (i == 0) ? (o1 == 1 && o2 == 2) : ok && o1 == 1 && o2 == 2 && gap[0] == 4 && gap[1] == 9;
        end
        check(ok, "S5 6581 in socket 1: 1 and 2, read four and nine cycles after the saw's start, 16 times");
        for (i = 0; i < 16; i = i + 1) begin osc3(1); ok = (i == 0) ? (o1 == 0 && o2 == 2) : ok && o1 == 0 && o2 == 2; end
        check(ok, "S5 8580 in socket 2: 0 and 2, 16 times");
        k1 = 2; k2 = 1; osc3(0); ok = o1 == 0 && o2 == 2; osc3(1); check(ok && o1 == 1 && o2 == 2, "S5 the two the other way round");
        k1 = 3; k2 = 0; ver(0, v); check(v == 48'h534B1009030F, "S5 the SIDKick pico names itself in socket 1");
        osc3(1); check(o1 == 8'hFF && o2 == 8'hFF, "S5 the empty socket reads $FF");
        k1 = 0; k2 = 3; ver(1, v); check(v == 48'h534B1009030F, "S5 and in socket 2");
        k1 = 1; k2 = 2; w0 = c1.nwr; cwr(1, 3); #2000; mwr(1, 0, 24, 8'h33); mrd(1, 0, 24, q);
        check(c1.nwr == w0 && q == 8'hFF, "S5 the machine's accesses are ignored during the detection");
        cwr(1, 0); cwr(2, 0); #3000; check(rst_o, "S9 after the detection RESET goes low");
        cwr(3, 0); #20000; crd(3, q); check(!q[7], "a sequence without the detection mode does not start");

        // ---- S1 the machine's accesses
        cwr(1, 3); #60000; check(!rst_o && c1.r[24] == 0 && c2.r[24] == 0, "S9 switched on: the chips are reset, 32 us later the line is free");
        ok = 1;
        for (i = 0; i < 25; i = i + 1) begin mwr(1, 0, i, 8'hA0 + i); mwr(2, 0, i, 8'h50 + i); end
        #5000; for (i = 0; i < 25; i = i + 1) if (c1.r[i] != 8'hA0 + i || c2.r[i] != 8'h50 + i) ok = 0;
        check(ok, "S1 25 registers of each chip, written as fast as the queue takes them");
        ok = 1;
        for (i = 0; i < 25; i = i + 1) begin mrd(1, 0, i, q); if (q != 8'hA0 + i) ok = 0; mrd(2, 0, i, q); if (q != 8'h50 + i) ok = 0; end
        check(ok, "S2 and read back");
        w0 = c1.nwr; mwr(3, 0, 24, 8'h77); #3000; check(c1.nwr == w0 + 1 && c1.r[24] == 8'h77 && c2.r[24] == 8'h77, "S4 one write to both chips");
        w0 = c2.nrd; mrd(3, 0, 24, q); check(q == 8'h77 && c2.nrd == w0, "S4 a read of both goes to socket 1 alone");
        mwr(1, 0, 24, 8'h12); mwr(1, 0, 24, 8'h34); mrd(1, 0, 24, q); check(q == 8'h34, "S2 two writes and a read in a row keep their order (INC)");
        t0 = $realtime; mrd(1, 0, 24, q); $display("     a read took %0d ns", $rtoi($realtime - t0)); check($realtime - t0 < 2400, "S2 a read alone waits at most about two SID cycles");
        cwr(1, 1); #60000; w0 = c2.nwr; mwr(2, 0, 24, 8'h44); mrd(2, 0, 24, q); #3000; check(c2.nwr == w0 && q == 8'hFF, "S1 a socket that is not enabled takes nothing and reads $FF");

        // ---- S4 the split
        check(sid_a == 0, "S4 without the split the line is low");
        cwr(2, 2); #3000; check(sid_a == 1, "S4 with it the line rests high");
        mwr(1, 0, 24, 8'h61); mwr(1, 1, 24, 8'h62); #4000; check(c1.r[24] == 8'h61 && c1.r[56] == 8'h62, "S4 the dual chip's two SIDs");
        ok = 1; for (i = 0; i < 4; i = i + 1) begin mrd(1, i[0], 24, q); if (q != (i[0] ? 8'h62 : 8'h61) || rd_a != i[0]) ok = 0; end
        check(ok, "S4 and a read has the line of its SID, high for the second, low for the first");
        cwr(2, 0);

        // ---- S3 the rates
        rate(24'd471859, 8866, 8869, "S3 886.7 kHz"); rate(24'd524288, 9851, 9854, "S3 985.2 kHz"); rate(24'd476206, 8948, 8951, "S3 894.9 kHz"); rate(24'd544235, 10226, 10229, "S3 1022.7 kHz");
        $display("     PHI2 high %0d to %0d ns, low at least %0d ns", $rtoi(hi_min), $rtoi(hi_max), $rtoi(lo_min));
        check(hi_min > 500 && hi_max < 520 && lo_min > 440, "S3 PHI2 high 16 ticks, low at least 440 ns, no runt");

        // ---- S9 the pause, the resets
        held = 1; #5000; n = np; #50000; check(np == n && !phi2, "S9 the pause: PHI2 rests low");
        held = 0; #5000; check(np > n, "S9 and runs on");
        mwr(1, 0, 24, 8'h0F); #3000; rst = 1; #1000; check(rst_o && !wait_o, "S9 the machine's reset pulls the port's RESET"); rst = 0; #20000; check(rst_o, "S9 for 32 us more"); #20000;
        check(!rst_o && c1.r[24] == 0, "S9 and the chip is silent");
        req = 1; req_sel = 1; req_we = 0; @(posedge clk); #1 req = 0; rst = 1; @(posedge clk); #1; @(posedge clk); #1; check(!wait_o, "S9 a reset ends a waiting read"); rst = 0; #60000;
        cpu_rst = 1; #1000 cpu_rst = 0; #60000; n = np; #5000; crd(1, q); check(q == 0 && gains == 0 && np == n && sid1 && sid2, "S6 the application's reset switches the sockets off");
        check(port.errs == 0, "S1 no driver against another, DIR turned with OE off, selects inside PHI2");
        if (fails == 0) $display("PASS tb_sid_sockets"); else $display("FAILED tb_sid_sockets: %0d", fails);
        $finish;
    end
    initial begin #200000000 $display("FAIL timeout"); $finish; end
endmodule
