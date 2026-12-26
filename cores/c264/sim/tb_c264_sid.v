// T369: the SID card of the C264 core. The machine is the whole c264_core; the KERNAL array holds a monitor of a few bytes (made here, no Commodore code) that runs
// a piece of 6502 code the bench puts at $0500, so every register access below is one of the machine's CPU on the machine's bus.
`timescale 1ns / 1ps
module tb_c264_sid;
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
        .cpu_rst(1'b0), .adc_bclk(1'b0), .adc_lrck(1'b0), .adc_sdo(1'b0), .sk_d_i(8'hFF),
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

    // ---- the observers
    wire [31:0] f0 = dut.sidcard.core.control.f[0];              // FC lo, FC hi, RES/FILT, MODE/VOL of the SID
    integer passes = 0, sats = 0, mx = 0, mn = 0, rises = 0;
    reg meas = 0, low = 0;
    always @(posedge sys_clk) begin
        if (dut.sidcard.start) passes <= passes + 1;
        if (dut.audio.cnt == 10'd655 && (dut.audio.sat == 24'sh7FFFFF || dut.audio.sat == 24'sh800000)) sats <= sats + 1;
    end
    always @(posedge mclk) if (meas) begin
        if (audio_l > mx) mx = audio_l;
        if (audio_l < mn) mn = audio_l;
        if (audio_l < -300000) low = 1;
        if (low && audio_l > 300000) begin low = 0; rises = rises + 1; end
    end
    task measure(input integer us);
        begin mx = -9000000; mn = 9000000; rises = 0; low = 0; meas = 1; #(us * 1000.0); meas = 0; end
    endtask
    task clocks(output integer n);                               // the SID's cycles in 1/20 s of sys_clk
        integer p; begin p = passes; repeat (1576389) @(posedge sys_clk); n = passes - p; end
    endtask
    task machine_reset_n(input integer ns); begin reset_req = 1; #(ns); reset_req = 0; wait (!running); wait (running); #100000; end endtask
    task machine_reset; machine_reset_n(2000); endtask
    function integer rlen(input integer k);
        case (k) 0: rlen = 2000; 1: rlen = 2250; 2: rlen = 2713; 3: rlen = 3171; 4: rlen = 3933; default: rlen = 5141; endcase
    endfunction
    task tone(input [15:0] fr, input [7:0] ctl);                 // three voices in step, sustain at full level
        integer v;
        begin
            for (v = 0; v < 21; v = v + 7) begin
                cw(16'hFD44 + v, 8'h08);
                cw(16'hFD40 + v, fr[7:0]); cw(16'hFD41 + v, fr[15:8]); cw(16'hFD42 + v, 8'h00); cw(16'hFD43 + v, 8'h08);
                cw(16'hFD45 + v, 8'h00); cw(16'hFD46 + v, 8'hF0);
            end
            for (v = 0; v < 21; v = v + 7) cw(16'hFD44 + v, ctl);
        end
    endtask

    integer s, i, sl, n, p0, p1, okw, okr, okm, k, chp, ck, okd;
    reg [7:0] r0, rm [0:1];
    reg [15:0] ad;
    reg [7:0] q, q2, d;
    reg [2:0] want;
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

        // ---- S1 off, as after power on: nothing answers, nothing is taken
        cw(16'hFD58, 8'h0F); cw(16'hFE98, 8'h0E); cw(16'hD418, 8'h0D);
        cr(16'hFD5D, q); cr(16'hFE9D, q2);
        check(q == 8'hFF && q2 == 8'hFF, "S1 off: $FD40 and $FE80 read $FF as before");
        check(f0 == 32'd0 && dut.sidcard.audio == 0, "S1 off: the SID takes no write and is silent");

        // ---- S4 the clock, PAL
        cwr(17'h0B4, 8'h02);
        clocks(n); $display("     single clock, PAL: %0d cycles in 1/20 s", n);
        check(n >= 44334 && n <= 44338, "S4 the machine's single clock, PAL: 886.7 kHz");
        cwr(17'h0B6, 8'h01);
        clocks(n); $display("     C64 clock, PAL: %0d cycles in 1/20 s", n);
        check(n >= 49260 && n <= 49264, "S4 the C64's clock, PAL: 985.2 kHz");
        cwr(17'h0B6, 8'h00);

        // ---- S3 a card that was just switched on reads like the ReSeed: zeroes, $FF at the paddles
        okr = 1;
        for (i = 0; i < 32; i = i + 1) begin
            cr(16'hFD40 + i, q);
            if (q !== ((i == 25 || i == 26) ? 8'hFF : 8'h00)) begin okr = 0; $display("     $FD%02x reads %02x", 8'h40 + i, q); end
        end
        check(okr == 1, "S3 after switching on: $00 everywhere, $FF at POTX and POTY");

        // ---- S2 the four address settings, in double and in single clock: which of $FD58, $FE98, $D418 reaches the SID; the RAM under $D418 has every write
        for (sl = 0; sl < 2; sl = sl + 1) begin
            pc = 16'h0500; em(8'hAD); em(8'h13); em(8'hFF); em(8'h29); em(8'hFD); em(8'h09); em(sl ? 8'h02 : 8'h00); em(8'h8D); em(8'h13); em(8'hFF); go; fin;
            for (s = 0; s < 4; s = s + 1) begin
                case (s) 0: want = 3'b011; 1: want = 3'b001; 2: want = 3'b010; default: want = 3'b111; endcase
                okw = 1; okr = 1; okm = 1;
                for (i = 0; i < 3; i = i + 1) begin
                    ad = (i == 0) ? 16'hFD58 : (i == 1) ? 16'hFE98 : 16'hD418;
                    d = 8'h10 + s * 4 + i + 1;
                    cwr(17'h0B5, 8'h00); cw(16'hFD58, 8'h20);
                    cwr(17'h0B5, s);
                    cw(ad, d); #5000;
                    if ((f0[7:0] == d) != want[i]) begin okw = 0; $display("     setting %0d, write %h: VOL %h", s, ad, f0[7:0]); end
                    if (i < 2) begin
                        cr(ad + 5, q);                          // $1D: the value of the last write on the SID's bus
                        if (q !== (want[i] ? d : 8'hFF)) begin okr = 0; $display("     setting %0d, read %h: %h", s, ad + 16'd5, q); end
                    end else begin
                        cr(16'hD418, q);                        // ROM on: the ROM's byte, not the SID's
                        pc = 16'h0500; em(8'h8D); em(8'h3F); em(8'hFF); em(8'hAD); em(8'h18); em(8'hD4); em(8'h8D); em(8'h10); em(8'h04); em(8'h8D); em(8'h3E); em(8'hFF); go; fin;
                        dma(0, 0, 16'h0410, 8'h00, q2);
                        if (q !== 8'hEA || q2 !== d) begin okm = 0; $display("     setting %0d, $D418: ROM %h RAM %h", s, q, q2); end
                    end
                end
                $display("     address setting %0d, %0s clock", s, sl ? "single" : "double");
                check(okw, "S2 the writes reach the SID at the addresses of the setting and at no other");
                check(okr, "S2 the reads answer at the addresses of the setting, elsewhere $FF");
                check(okm, "S2 $D418: the RAM takes the write, a read is the ROM's or the RAM's");
            end
        end
        pc = 16'h0500; em(8'hAD); em(8'h13); em(8'hFF); em(8'h29); em(8'hFD); em(8'h8D); em(8'h13); em(8'hFF); go; fin;

        // ---- S6 the neighbours keep their registers with every address of the card on
        cw(16'hFD30, 8'hA5); cr(16'hFD30, q); check(q == 8'hA5 && dut.keyrow == 8'hA5, "S6 the keyboard's 6529 at $FD30");
        cwr(17'h0B2, 8'h10); cr(16'hFD10, q); check(q == 8'hFF, "S6 the 6529 at $FD10: SENSE released");
        cwr(17'h0B2, 8'h00);
        cw(16'hFDD1, 8'h00); check(dut.roml == 2'd1 && dut.romh == 2'd0, "S6 the ROM bank register at $FDD0");
        cw(16'hFDD0, 8'h00); check(dut.roml == 2'd0, "S6 and back");
        cw(16'hFEF0, 8'h0A); #5000; cr(16'hFEF0, q); check(q == 8'hFF && f0[7:0] != 8'h0A, "S6 the 1551's $FEF0 is not the card's");

        // ---- S3 OSC3 and ENV3
        cwr(17'h0B5, 8'h00); cw(16'hFD58, 8'h00);
        tone(16'h1CD6, 8'h41);
        #3000000;
        cr(16'hFD5C, q); check(q == 8'hFF, "S3 ENV3 reads the sustain level");
        cw(16'hFD52, 8'h21); cr(16'hFD5B, q); #137000; cr(16'hFD5B, q2); $display("     OSC3 %h %h", q, q2);
        check(q != q2 && q != 8'hFF, "S3 OSC3 moves");
        cw(16'hFD52, 8'h41);

        // ---- S4 the pitch; S5 the level of the SID alone (8580)
        tone(16'h1CD6, 8'h41); cw(16'hFD58, 8'h0F);
        #60000000; sats = 0;
        measure(100000); p1 = mx - mn; $display("     three pulses at $1CD6, single clock: %0d periods in 100 ms, %0d peak to peak", rises, p1);
        check(rises >= 38 && rises <= 40, "S4 $1CD6 is 390 Hz with the machine's clock");
        check(p1 > 5500000 && p1 < 6300000, "S5 three full voices: 5.9 M peak to peak of 16.8 M");
        cwr(17'h0B6, 8'h01);
        #5000000; measure(100000); $display("     C64 clock: %0d periods in 100 ms", rises);
        check(rises >= 42 && rises <= 44, "S4 $1CD6 is 433 Hz with the C64's clock");

        // ---- S5 the TED alone with the card on and off, both at full level together
        cw(16'hFD58, 8'h00);
        cw(16'hFF0E, 8'h00); cw(16'hFF12, 8'h03); cw(16'hFF0F, 8'h00); cw(16'hFF10, 8'h03); cw(16'hFF11, 8'h18);
        #60000000; measure(40000); p1 = mx - mn;
        cwr(17'h0B4, 8'h00);
        #60000000; measure(40000); p0 = mx - mn;
        $display("     TED, one voice at volume 8: %0d with the card off, %0d with it on", p0, p1);
        check(p1 > p0 / 2 - p0 / 50 && p1 < p0 / 2 + p0 / 50, "S5 the TED is at half its level while the card is on");
        cwr(17'h0B4, 8'h02); cw(16'hFF11, 8'h38);
        tone(16'h1CD6, 8'h41); cw(16'hFD58, 8'h0F);
        #60000000; sats = 0; measure(100000); $display("     SID and TED at full level: %0d .. %0d, %0d samples at full scale", mn, mx, sats);
        check(sats == 0 && mx > 5000000, "S5 three SID voices and both TED voices do not clip");
        cwr(17'h0B4, 8'h01); cw(16'hFD58, 8'h0F); tone(16'h1CD6, 8'h41);
        #60000000; sats = 0; measure(100000); $display("     6581, SID and TED at full level: %0d .. %0d, %0d samples at full scale", mn, mx, sats);
        check(sats == 0 && mx > 5000000, "S5 the same with the 6581");
        cwr(17'h0B4, 8'h02); cw(16'hFD58, 8'h0F); tone(16'h1CD6, 8'h41);
        cw(16'hFF11, 8'h00);

        // ---- S7 the pause
        halt_req = 1; #100000; n = passes; q = f0[7:0]; #2000000;
        check(passes == n && audio_l == 0 && halted, "S7 the pause: the SID stands, the sound is 0");
        halt_req = 0; #40000000; measure(40000);
        check(f0[7:0] == q && rises >= 16, "S7 and it plays on");

        // ---- S8 reset, off, on
        machine_reset;
        check(f0 == 32'd0, "S8 the machine's reset clears the SID");
        #250000000; measure(20000); $display("     after the reset: %0d .. %0d", mn, mx);
        check(mx - mn < 50 && mx < 1500 && mn > -1500, "S8 silent after the reset");
        cw(16'hFD58, 8'h0F); tone(16'h1CD6, 8'h41); #1000000;
        cwr(17'h0B4, 8'h00); #50000;
        check(f0 == 32'd0 && dut.audio.sdc == 0 && dut.audio.mix == dut.audio.s8, "S8 switched off while it plays: registers cleared, the sound is the TED's alone");
        cwr(17'h0B4, 8'h01); #50000;
        check(f0 == 32'd0, "S8 switched on again: it starts cleared");

        // ---- S9 the DigiBlaster, 8580
        cwr(17'h0B4, 8'h02); cw(16'hFD58, 8'h0F); #300000000;
        wave(16'hFD5E); #20000000; measure(20000); fin; $display("     DigiBlaster off: %0d .. %0d", mn, mx); check(mx - mn < 3000, "S9 off: writes to $FD5E are silent");
        cwr(17'h0B7, 8'h01);
        #20000000;
        wave(16'hFD5E); #30000000; measure(20000); p1 = mx - mn; fin; $display("     $FD5E, volume 15: %0d peak to peak", p1);
        check(p1 > 5000000 && p1 < 6300000, "S9 $FD5E: the DAC's full swing is that of three voices");
        wave(16'hFE9E); #30000000; measure(20000); fin; check(mx - mn > 5000000, "S9 $FE9E is the same DAC");
        cw(16'hFD55, 8'h00); cw(16'hFD56, 8'h08); cw(16'hFD57, 8'h08); cw(16'hFD58, 8'h1F);
        wave(16'hFD5E); #30000000; measure(20000); fin; $display("     through the low pass: %0d", mx - mn);
        check(mx - mn > 50000 && mx - mn < p1 / 3, "S9 the SID's filter acts on it");
        cw(16'hFD57, 8'h00); cw(16'hFD58, 8'h00); #300000000;
        wave(16'hFD5E); #30000000; measure(20000); fin; check(mx - mn < 3000, "S9 volume 0: silent");
        cwr(17'h0B4, 8'h01); cw(16'hFD58, 8'h0F);
        #60000000; wave(16'hFD5E); #30000000; measure(20000); fin; $display("     6581: %0d peak to peak", mx - mn);
        check(mx - mn > 4000000, "S9 the DAC plays with the 6581 too");
        cw(16'hFD5E, 8'hC0); machine_reset; check(dut.sidcard.dac == 8'h80, "S9 the reset puts the DAC to $80");

        // ---- chip detection by OSC3 right after a reset: $FF to $FD52, $FD4E, $FD4F, $20 to $FD52, four cycles later LDA $FD5B. The code runs from the reset
        // (the reset vector points at a stub that calls it), so only the reset's length differs; the result has to be the same after every one, both chips, both clocks
        pc = 16'h0600;
        em(8'hA9); em(8'hFF); em(8'h8D); em(8'h52); em(8'hFD); em(8'h8D); em(8'h4E); em(8'hFD); em(8'h8D); em(8'h4F); em(8'hFD);
        em(8'hA9); em(8'h20); em(8'h8D); em(8'h52); em(8'hFD); em(8'hAD); em(8'h5B); em(8'hFD); em(8'h8D); em(8'h12); em(8'h04); em(8'h60);
        krn(14'h2100, 8'h78); krn(14'h2101, 8'hA2); krn(14'h2102, 8'hFF); krn(14'h2103, 8'h9A); krn(14'h2104, 8'h20); krn(14'h2105, 8'h00); krn(14'h2106, 8'h06);
        krn(14'h2107, 8'h4C); krn(14'h2108, 8'h00); krn(14'h2109, 8'hE0);
        krn(14'h3FFD, 8'hE1);
        okd = 1;
        for (chp = 1; chp <= 2; chp = chp + 1)
            for (ck = 0; ck < 2; ck = ck + 1) begin
                cwr(17'h0B4, chp); cwr(17'h0B6, ck);
                for (k = 0; k < 6; k = k + 1) begin
                    dma(0, 1, 16'h0412, 8'h00, x);
                    machine_reset_n(rlen(k));
                    dma(0, 0, 16'h0412, 8'h00, q);
                    if (k == 0) r0 = q;
                    if (q !== r0) begin okd = 0; $display("     chip %0d, clock %0d, reset %0d ns: OSC3 %h (first %h)", chp, ck, rlen(k), q, r0); end
                end
                $display("     OSC3 after the reset, chip %0d, %0s clock: %h", chp, ck ? "C64" : "Plus/4", r0);
                if (chp == 1) rm[ck] = r0; else if (r0 === rm[ck]) okd = 0;     // the chips read differently: that is what the detection tells them by
            end
        krn(14'h3FFD, 8'hE0);
        check(okd == 1, "S3 chip detection by OSC3 after resets of any length: same result, both chips differ");

        // ---- S4 the clock, NTSC
        cwr(17'h0A5, 8'h01); machine_reset;
        cwr(17'h0B6, 8'h00); clocks(n); $display("     single clock, NTSC: %0d cycles in 1/20 s", n);
        check(n >= 44742 && n <= 44746, "S4 the machine's single clock, NTSC: 894.9 kHz");
        cwr(17'h0B6, 8'h01); clocks(n); $display("     C64 clock, NTSC: %0d cycles in 1/20 s", n);
        check(n >= 51134 && n <= 51139, "S4 the C64's clock, NTSC: 1022.7 kHz");

        if (fails == 0) $display("PASS tb_c264_sid"); else $display("FAILED tb_c264_sid: %0d", fails);
        $finish;
    end
endmodule
