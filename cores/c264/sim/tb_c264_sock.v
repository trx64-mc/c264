// A real SID in the board's sockets on the whole C264 core (c264_core with TED, T65, c264_sock.v and sid_sockets.v), with chip models at the port
// (cores/common/sid_sockets/sim/sock_chip.v). The monitor and the 6502 pieces are tb_c264_sid.v's: every access below is the machine's CPU on the machine's bus.
`timescale 1ns / 1ps
module tb_c264_sock;
    reg sys_clk = 0, cpu_clk = 0, mclk = 0;
    always #15.859 sys_clk = ~sys_clk;
    always #20 cpu_clk = ~cpu_clk;                  // the app's bus and the picture's DDR2 clock: slower than on the board, nothing here depends on them
    always #40.69 mclk = ~mclk;
    reg sys_rst = 1, reset_req = 1, halt_req = 0;
    wire halted, running;
    reg dma_req_tgl = 0, dma_we = 0, dma_rom = 0;
    reg [15:0] dma_addr = 0;
    reg [7:0] dma_wdata = 0;
    wire dma_done_tgl;
    wire [7:0] dma_rdata, win_wd, ram_rdata;
    wire win_use, win_rom, win_we;
    wire [15:0] win_addr;
    wire signed [23:0] audio_l, audio_r;
    reg cw_we = 0;
    reg [16:0] cw_addr = 0;
    reg [7:0] cw_wdata = 0;
    // the port, two chips in the sockets, the codec's ADC with a standing level on each channel
    wire phi2, ahi_t, srw, aoen, d_t, ddir, doen, sid1, sid2, sid_a, rst_o; wire [15:0] saddr; wire [7:0] d_o, d_i, bus, q1, q2; wire v1, v2;
    reg [3:0] k1 = 1, k2 = 2;
    sock_chip c1 (.kind(k1), .phi2(phi2), .cs_n(sid1), .rw(srw), .rst_n(~rst_o), .a5(sid_a), .a(saddr[4:0]), .d_i(bus), .d_o(q1), .drive(v1));
    sock_chip c2 (.kind(k2), .phi2(phi2), .cs_n(sid2), .rw(srw), .rst_n(~rst_o), .a5(sid_a), .a(saddr[4:0]), .d_i(bus), .d_o(q2), .drive(v2));
    sock_port port (.clk(sys_clk), .phi2(phi2), .ahi_t(ahi_t), .rw(srw), .aoen(aoen), .d_t(d_t), .ddir(ddir), .doen(doen), .sid1(sid1), .sid2(sid2), .sid_a(sid_a), .addr(saddr), .d_o(d_o),
        .d_i(d_i), .bus(bus), .c1_d(q1), .c2_d(q2), .c1_drv(v1), .c2_drv(v2));
    reg [7:0] mc = 0; reg bclk = 0, lrck = 0, sdo = 0; wire [4:0] mpos = mc[6:2];
    localparam [23:0] ADC_L = 24'h100000, ADC_R = 24'hF80000;
    always @(posedge mclk) begin
        mc <= mc + 8'd1; bclk <= mc[1]; if (mc[1:0] == 2'b11) lrck <= (mc + 8'd1) >> 7;
        if (mc[1:0] == 2'b00) sdo <= (mpos >= 1 && mpos <= 24) ? (mc[7] ? ADC_R[24 - mpos] : ADC_L[24 - mpos]) : 1'b0;
    end
    c264_core dut (
        .sys_clk(sys_clk), .sys_rst(sys_rst), .cpu_clk(cpu_clk), .mclk(mclk), .ui_clk(cpu_clk), .ui_rst(1'b0),
        .reset_req(reset_req), .halt_req(halt_req), .halted(halted), .running(running),
        .keys(64'd0), .joy1(5'd0), .joy2(5'd0), .restore(1'b0),
        .tp_read_pin(1'b1), .tp_sense_pin(1'b1), .iec_atn_i(1'b1), .iec_clk_i(1'b1), .iec_data_i(1'b1), .iec_atn_o(), .iec_clk_o(), .iec_data_o(),
        .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata), .dma_rom(dma_rom),
        .dma_done_tgl(dma_done_tgl), .dma_rdata(dma_rdata), .dbg_busy(1'b0),
        .win_port_use(win_use), .win_port_addr(win_addr), .win_port_rom(win_rom), .win_port_we(win_we), .win_port_wdata(win_wd),
        .port_req(win_use), .port_addr(win_addr), .port_rom(win_rom), .port_we(win_we), .port_wdata(win_wd), .ram_rdata(ram_rdata),
        .pix_color(), .pix_x(), .pix_y(), .audio_l(audio_l), .audio_r(audio_r),
        .cpu_rst(1'b0), .adc_bclk(bclk), .adc_lrck(lrck), .adc_sdo(sdo), .sk_phi2(phi2), .sk_addr(saddr), .sk_ahi_t(ahi_t), .sk_rw(srw), .sk_aoen(aoen), .sk_d_o(d_o), .sk_d_t(d_t),
        .sk_d_i(d_i), .sk_ddir(ddir), .sk_doen(doen), .sk_sid1(sid1), .sk_sid2(sid2), .sk_sid_a(sid_a), .sk_rst_o(rst_o),
        .cw_we(cw_we), .cw_re(1'b0), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(), .cw_ack(), .cw_irq(),
        .px_we(), .px_re(), .px_rdata(8'd0), .px_ev_vsync(1'b0), .px_ev_flip(1'b0),
        .build(32'd0), .ddr_cal(64'd0), .dbg_re(1'b0), .dbg_addr(12'd0), .j_rdata(), .j_rvalid(),
        .e_addr(), .e_cmd(), .e_en(), .e_rdy(1'b1), .e_wdf_data(), .e_wdf_mask(), .e_wdf_wren(),
        .tp_motor_on(), .tp_write(), .tp_pin(), .av_hs(), .av_vs());

    integer fails = 0;
    task check(input ok, input [8*90-1:0] what);
        begin
            if (ok) $display("ok   %0s", what);
            else begin $display("FAIL %0s", what); fails = fails + 1; end
        end
    endtask

    // ---- the app's side
    task cwr(input [16:0] a, input [7:0] d);
        begin @(posedge cpu_clk); cw_addr <= a; cw_wdata <= d; cw_we <= 1; @(posedge cpu_clk); cw_we <= 0; repeat (12) @(posedge sys_clk); end
    endtask
    task dma(input rom, input we, input [15:0] a, input [7:0] d, output [7:0] q);
        reg t;
        begin
            t = dma_done_tgl;
            @(posedge sys_clk);
            dma_rom <= rom; dma_we <= we; dma_addr <= a; dma_wdata <= d; dma_req_tgl <= ~dma_req_tgl;
            wait (dma_done_tgl != t);
            @(posedge sys_clk);
            q = dma_rdata;
        end
    endtask
    reg [7:0] x;
    task krn(input [13:0] o, input [7:0] d); dma(1, 1, o[13] ? {3'b001, o[12:0]} : {3'b010, o[12:0]}, d, x); endtask

    // ---- the machine's side: a piece of code at $0500, started by $0400 = 1, done when $0400 is 0 again
    reg [15:0] pc;
    task em(input [7:0] b); begin dma(0, 1, pc, b, x); pc = pc + 1; end endtask
    task go; begin em(8'h60); dma(0, 1, 16'h0400, 8'h01, x); end endtask
    task fin; begin x = 1; while (x != 0) dma(0, 0, 16'h0400, 8'h00, x); end endtask
    task cw(input [15:0] a, input [7:0] d); begin pc = 16'h0500; em(8'hA9); em(d); em(8'h8D); em(a[7:0]); em(a[15:8]); go; fin; end endtask
    task cr(input [15:0] a, output [7:0] q);
        begin pc = 16'h0500; em(8'hAD); em(a[7:0]); em(a[15:8]); em(8'h8D); em(8'h10); em(8'h04); go; fin; dma(0, 0, 16'h0410, 8'h00, q); end
    endtask
    // the DigiBlaster as a square wave between lo and hi, about 1.7 kHz, some 90 ms
    task wave(input [15:0] a);
        begin
            pc = 16'h0500;
            em(8'hA0); em(8'd150);
            em(8'hA9); em(8'hFF); em(8'h8D); em(a[7:0]); em(a[15:8]); em(8'hA2); em(8'd100); em(8'hCA); em(8'hD0); em(8'hFD);
            em(8'hA9); em(8'h00); em(8'h8D); em(a[7:0]); em(a[15:8]); em(8'hA2); em(8'd100); em(8'hCA); em(8'hD0); em(8'hFD);
            em(8'h88); em(8'hD0); em(8'hE9); go;
        end
    endtask

    integer np = 0; always @(posedge phi2) np = np + 1;
    task rate(input [7:0] c64, input integer lo, input integer hi, input [8*90-1:0] w);
        integer p; begin cwr(17'h0B6, c64); #100000; p = np; repeat (1576389) @(posedge sys_clk); $display("     %0d cycles in 1/20 s", np - p); check(np - p >= lo && np - p <= hi, w); end
    endtask
    task machine_reset; begin reset_req = 1; #2000; reset_req = 0; wait (!running); wait (running); #100000; end endtask
    task route(input [7:0] r, input [7:0] ctl, input [7:0] en); begin cwr(17'h0B8, r); cwr(17'h0D2, ctl); cwr(17'h0D1, en); #60000; end endtask
    // which SID has the byte written to ad: {chip 2, chip 1 upper half, chip 1}
    reg [2:0] got;
    task probe(input [15:0] ad, input [7:0] d);
        begin
            c1.r[24] = 8'hEE; c1.r[56] = 8'hEE; c2.r[24] = 8'hEE; c2.r[56] = 8'hEE;
            cw(ad, d); #5000; got = {c2.r[24] == d || c2.r[56] == d, c1.r[56] == d, c1.r[24] == d};
        end
    endtask

    function near(input integer v); near = v > 32'sh0007FFC0 && v < 32'sh00080040; endfunction    // the TED's own level may move by a few steps meanwhile
    integer s, i, sl, n, okw, okr; reg [15:0] ad; reg [7:0] q, r2; reg [2:0] want; reg signed [23:0] a0, a1;
    initial begin
        #200; sys_rst = 0;
        // the monitor at $E000: SEI, LDX #$FF, TXS, LDA #0, STA $0400; wait for $0400, JSR $0500, clear it. The rest of the array is $EA
        cwr(17'h0B0, 8'h00); cwr(17'h0A1, 8'h01); cwr(17'h0A2, 8'h01);
        for (i = 0; i < 16384; i = i + 1) if (i < 14'h0010 || (i >= 14'h1400 && i < 14'h1420) || i >= 14'h3FF0) krn(i, 8'hEA);
        krn(14'h2000, 8'h78); krn(14'h2001, 8'hA2); krn(14'h2002, 8'hFF); krn(14'h2003, 8'h9A); krn(14'h2004, 8'hA9); krn(14'h2005, 8'h00);
        krn(14'h2006, 8'h8D); krn(14'h2007, 8'h00); krn(14'h2008, 8'h04);
        krn(14'h2009, 8'hAD); krn(14'h200A, 8'h00); krn(14'h200B, 8'h04); krn(14'h200C, 8'hF0); krn(14'h200D, 8'hFB);
        krn(14'h200E, 8'h20); krn(14'h200F, 8'h00); krn(14'h2010, 8'h05); krn(14'h2011, 8'hA9); krn(14'h2012, 8'h00);
        krn(14'h2013, 8'h8D); krn(14'h2014, 8'h00); krn(14'h2015, 8'h04); krn(14'h2016, 8'h4C); krn(14'h2017, 8'h09); krn(14'h2018, 8'hE0);
        krn(14'h3FFC, 8'h00); krn(14'h3FFD, 8'hE0);
        machine_reset;

        cwr(17'h0D8, 8'h80); cwr(17'h0D9, 8'h80); cwr(17'h0DA, 8'h80); cwr(17'h0DB, 8'h80);

        // ---- S6, S10 nothing chosen: the port is still, the addresses are free
        n = np; cw(16'hFD58, 8'h0F); cr(16'hFD5B, q);
        check(np == n && q == 8'hFF && sid1 && sid2 && aoen && doen, "S10 no socket chosen: no cycle on the port, $FD40 reads $FF");

        // ---- S4 one chip, the four address settings, in either socket and in both clocks; S2 the reads
        for (sl = 0; sl < 2; sl = sl + 1) begin
            pc = 16'h0500; em(8'hAD); em(8'h13); em(8'hFF); em(8'h29); em(8'hFD); em(8'h09); em(sl ? 8'h02 : 8'h00); em(8'h8D); em(8'h13); em(8'hFF); go; fin;
            for (s = 0; s < 8; s = s + 1) begin
                route(s[2] ? 8'h02 : 8'h01, 8'h00, s[2] ? 8'h02 : 8'h01); cwr(17'h0B5, s[1:0]);
                case (s[1:0]) 0: want = 3'b011; 1: want = 3'b001; 2: want = 3'b010; default: want = 3'b111; endcase
                okw = 1; okr = 1;
                for (i = 0; i < 3; i = i + 1) begin
                    ad = (i == 0) ? 16'hFD58 : (i == 1) ? 16'hFE98 : 16'hD418;
                    probe(ad, 8'h10 + s * 4 + i); if (got != (want[i] ? (s[2] ? 3'b100 : 3'b001) : 3'b000)) begin okw = 0; $display("     setting %0d %h: %b", s, ad, got); end
                    if (i < 2) begin cr(ad, q); if (q != (want[i] ? 8'h10 + s * 4 + i : 8'hFF)) begin okr = 0; $display("     setting %0d read %h: %h", s, ad, q); end end
                end
                $display("     socket %0d, address setting %0d, %0s clock", s[2] + 1, s[1:0], sl ? "single" : "double");
                check(okw, "S4 a write reaches this chip at the setting's addresses and at no other");
                check(okr, "S2 a read answers with the chip's byte, elsewhere $FF");
            end
            // INC: the read and the two writes of consecutive cycles
            route(8'h01, 8'h00, 8'h01); cwr(17'h0B5, 8'h00); n = c1.nwr; cw(16'hFD58, 8'h41);
            pc = 16'h0500; em(8'hEE); em(8'h58); em(8'hFD); em(8'hEE); em(8'h58); em(8'hFD); em(8'hAD); em(8'h58); em(8'hFD); em(8'h8D); em(8'h10); em(8'h04); go; fin; dma(0, 0, 16'h0410, 8'h00, q);
            check(q == 8'h43 && c1.r[24] == 8'h43 && c1.nwr == n + 5, "S2 INC twice: read, both writes, in order");
        end
        pc = 16'h0500; em(8'hAD); em(8'h13); em(8'hFF); em(8'h29); em(8'hFD); em(8'h8D); em(8'h13); em(8'hFF); go; fin;

        // ---- S4 stereo: the second SID at $FE80 or $D420, in socket 2 or in socket 1's dual chip
        for (s = 0; s < 4; s = s + 1) begin
            route(8'h05 | (s[0] ? 8'h10 : 0) | (s[1] ? 8'h08 : 0), s[1] ? 8'h02 : 8'h00, s[1] ? 8'h01 : 8'h03); cwr(17'h0B5, 8'h03);
            want = s[1] ? 3'b010 : 3'b100;
            probe(16'hFD58, 8'h21); okw = got == 3'b001;
            probe(16'hD418, 8'h22); okw = okw && got == 3'b001;
            probe(16'hFE98, 8'h23); okw = okw && got == (s[0] ? 3'b000 : want);
            probe(16'hD438, 8'h24); okw = okw && got == (s[0] ? want : 3'b000);
            cw(16'hFD58, 8'h25); if (!s[0]) cw(16'hFE98, 8'h26); cr(16'hFD58, q); cr(16'hFE98, r2);
            $display("     second SID %0s, %0s: reads %h %h", s[0] ? "$D420" : "$FE80", s[1] ? "the dual chip's" : "socket 2", q, r2);
            check(okw && q == 8'h25 && r2 == (s[0] ? 8'hFF : 8'h26), "S4 stereo: each SID at its address, reads too");
        end
        cwr(17'h0B5, 8'h00);

        // ---- S10 the keyboard, the ROM bank and the emulated card beside a socket
        route(8'h01, 8'h00, 8'h01);
        cw(16'hFD30, 8'hA5); cr(16'hFD30, q); check(q == 8'hA5, "S10 the keyboard's 6529 at $FD30");
        cw(16'hFD58, 8'h0F); #5000; check(dut.sidcard.core.control.f[0] == 0 && dut.sidcard.audio == 0, "S10 the emulated SID takes nothing and is silent");

        // ---- S3 the clock
        rate(0, 44334, 44338, "S3 Plus/4, PAL: 886.7 kHz"); rate(1, 49260, 49264, "S3 C64, PAL: 985.2 kHz"); cwr(17'h0B6, 8'h00);

        // ---- S8 the ADC's level through the whole core, S9 the pause
        #60000000; a0 = audio_l; a1 = audio_r; cwr(17'h0D9, 8'h00); cwr(17'h0DB, 8'h00); cwr(17'h0D8, 8'h00); cwr(17'h0DA, 8'h00); #100000;
        $display("     with the ADC %0d %0d, without %0d %0d", a0, a1, audio_l, audio_r);
        check(near(a0 - audio_l) && near(a1 - audio_r), "S8 both ADC channels at 0 dB on both sides");
        a0 = audio_l; a1 = audio_r;
        cwr(17'h0D9, 8'h80); #100000; check(audio_l - a0 > 24'sh0FFFC0 && audio_l - a0 < 24'sh100040 && audio_r - a1 < 64 && audio_r - a1 > -64, "S8 socket 1 on the left alone");
        halt_req = 1; #100000; n = np; #1000000; check(halted && np == n && !phi2 && audio_l == 0, "S9 the pause: PHI2 rests low, the sound is 0");
        halt_req = 0; #1000000; check(np > n, "S9 and runs on");
        cw(16'hFD58, 8'h0F); machine_reset; check(c1.r[24] == 0, "S9 the machine's reset silences the chip");
        cw(16'hFD58, 8'h0F); route(8'h02, 8'h00, 8'h02); check(c1.r[24] == 0, "S9 switched to the other socket: the first chip is reset");
        cr(16'hFD58, q); check(q == 8'h00, "S9 and the second starts cleared");

        // ---- S3 NTSC
        cwr(17'h0A5, 8'h01); machine_reset;
        rate(0, 44742, 44746, "S3 Plus/4, NTSC: 894.9 kHz"); rate(1, 51134, 51139, "S3 C64, NTSC: 1022.7 kHz");
        cw(16'hFD58, 8'h5C); cr(16'hFD58, q); check(q == 8'h5C, "S2 and a read in NTSC");
        check(port.errs == 0, "S1 no driver against another, selects inside PHI2 with a standing address");
        if (fails == 0) $display("PASS tb_c264_sock"); else $display("FAILED tb_c264_sock: %0d", fails);
        $finish;
    end
endmodule
