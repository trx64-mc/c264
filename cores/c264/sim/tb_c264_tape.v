// #527: the datasette's READ and SENSE pins as a program sees them, in the whole C264 core. A small program of this bench reads $01 and $FD10 in a loop (DDR $0F, as the KERNAL
// sets it, MOTOR on) and stores both; the bench takes the values off the bus as the CPU writes them. No ROM image is needed. Checked:
//   T1 no external datasette (TAPE_PIN 0), READ high, SENSE low: $01 bits 5-0 read 0, $FD10 bit 2 reads 1
//   T2 external datasette (TAPE_PIN $13), PLAY not pressed, READ high: $01 bits 5-0 read 0, $FD10 bit 2 reads 1
//   T3 PLAY pressed: $01 bit 4 follows READ (high, low, high, low), $FD10 bit 2 reads 0
//   T4 PLAY released again with READ high: as T2
// Run: TB=tb_c264_tape sh cores/c264/sim/run_sid.sh (the simulation image), or TB=tb_c264_tape sh run_boot.sh with any two 16 KB files (they are not used).
`timescale 1ns / 1ps
module tb_c264_tape;
    reg sys_clk = 0, cpu_clk = 0, mclk = 0, ui_clk = 0;
    always #15.859 sys_clk = ~sys_clk;
    always #5 cpu_clk = ~cpu_clk;
    always #40.69 mclk = ~mclk;
    always #6.667 ui_clk = ~ui_clk;
    reg sys_rst = 1, reset_req = 1;
    reg halt_req = 0;
    reg rd_pin = 1, sense_pin = 1;
    wire tp_motor_on, tp_write;
    wire [7:0] tp_pin;
    reg [63:0] keys = 0;
    wire halted, running;
    reg dma_req_tgl = 0, dma_we = 0, dma_rom = 0;
    reg [15:0] dma_addr = 0;
    reg [7:0] dma_wdata = 0;
    wire dma_done_tgl;
    wire [7:0] dma_rdata;
    wire win_use, win_rom, win_we;
    wire [15:0] win_addr;
    wire [7:0] win_wd, ram_rdata;
    wire [3:0] pix_color;
    wire [9:0] pix_x;
    wire [8:0] pix_y;
    wire signed [23:0] audio_l, audio_r;
    reg cw_we = 0, cw_re = 0;
    reg [16:0] cw_addr = 0;
    reg [7:0] cw_wdata = 0;
    wire [7:0] cw_rdata;
    wire iec_atn_o, iec_clk_o, iec_data_o;
    wire [26:0] e_addr;
    wire [2:0] e_cmd;
    wire e_en, e_wdf_wren;
    wire [127:0] e_wdf_data;
    wire [15:0] e_wdf_mask;
    c264_core dut (
        .sys_clk(sys_clk), .sys_rst(sys_rst), .cpu_clk(cpu_clk), .mclk(mclk), .ui_clk(ui_clk), .ui_rst(1'b0),
        .reset_req(reset_req), .halt_req(halt_req), .halted(halted), .running(running),
        .keys(keys), .joy1(5'd0), .joy2(5'd0), .restore(1'b0),
        .tp_read_pin(rd_pin), .tp_sense_pin(sense_pin), .tp_motor_on(tp_motor_on), .tp_write(tp_write), .tp_pin(tp_pin), .iec_atn_i(1'b1), .iec_clk_i(1'b1), .iec_data_i(1'b1), .iec_atn_o(iec_atn_o), .iec_clk_o(iec_clk_o), .iec_data_o(iec_data_o),
        .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata), .dma_rom(dma_rom),
        .dma_done_tgl(dma_done_tgl), .dma_rdata(dma_rdata), .dbg_busy(1'b0),
        .win_port_use(win_use), .win_port_addr(win_addr), .win_port_rom(win_rom), .win_port_we(win_we), .win_port_wdata(win_wd),
        .port_req(win_use), .port_addr(win_addr), .port_rom(win_rom), .port_we(win_we), .port_wdata(win_wd), .ram_rdata(ram_rdata),
        .pix_color(pix_color), .pix_x(pix_x), .pix_y(pix_y), .audio_l(audio_l), .audio_r(audio_r),
        .cpu_rst(1'b0), .adc_bclk(1'b0), .adc_lrck(1'b0), .adc_sdo(1'b0), .sk_d_i(8'hFF),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(), .cw_irq(),
        .px_we(), .px_re(), .px_rdata(8'd0), .px_ev_vsync(1'b0), .px_ev_flip(1'b0),
        .build(32'd0), .ddr_cal(64'd0), .dbg_re(1'b0), .dbg_addr(12'd0), .j_rdata(), .j_rvalid(),
        .e_addr(e_addr), .e_cmd(e_cmd), .e_en(e_en), .e_rdy(1'b1), .e_wdf_data(e_wdf_data), .e_wdf_mask(e_wdf_mask), .e_wdf_wren(e_wdf_wren));

    task cwr(input [16:0] a, input [7:0] d);
        begin @(posedge cpu_clk); cw_addr <= a; cw_wdata <= d; cw_we <= 1; @(posedge cpu_clk); cw_we <= 0; end
    endtask
    task dma(input rom, input we, input [15:0] a, input [7:0] d, output [7:0] q);
        reg t;
        begin
            t = dma_done_tgl;
            @(posedge sys_clk);
            dma_rom <= rom; dma_we <= we; dma_addr <= a; dma_wdata <= d;
            dma_req_tgl <= ~dma_req_tgl;
            wait (dma_done_tgl != t);
            @(posedge sys_clk);
            q = dma_rdata;
        end
    endtask

    reg [7:0] rom [0:16383], q;
    reg [7:0] p01 = 8'hxx, pfd10 = 8'hxx;
    integer i, n01 = 0, nfd = 0, fails = 0;
    always @(posedge sys_clk) if (!reset_req && dut.ted_en && dut.cpuenable && !dut.rnw) begin
        if (dut.cpu_addr == 16'h0200) begin p01 <= dut.cpu_data; n01 <= n01 + 1; end
        if (dut.cpu_addr == 16'h0201) begin pfd10 <= dut.cpu_data; nfd <= nfd + 1; end
    end
    task check(input [8*48-1:0] name, input read, input pressed);
        integer a, b;
        begin
            #60000 a = n01; b = nfd;                 // the loop takes about 20 us: values of the pins as they were are gone
            #200000;
            if (n01 - a > 2 && nfd - b > 2 && p01[5:0] === {1'b0, read, 4'b0000} && pfd10[2] === ~pressed) $display("ok   %0s: $01 = %02x, $FD10 = %02x", name, p01, pfd10);
            else begin $display("FAIL %0s: $01 = %02x, $FD10 = %02x, %0d samples", name, p01, pfd10, n01 - a); fails = fails + 1; end
        end
    endtask
    // $E000: sei, cld, ldx #$ff, txs, lda #$0f, sta $00, lda #$00, sta $01;  loop: lda $01, sta $0200, lda $fd10, sta $0201, jmp loop
    localparam [8*27-1:0] PROG = {8'h78, 8'hD8, 8'hA2, 8'hFF, 8'h9A, 8'hA9, 8'h0F, 8'h85, 8'h00, 8'hA9, 8'h00, 8'h85, 8'h01,
        8'hA5, 8'h01, 8'h8D, 8'h00, 8'h02, 8'hAD, 8'h10, 8'hFD, 8'h8D, 8'h01, 8'h02, 8'h4C, 8'h0D, 8'hE0};
    initial begin
        for (i = 0; i < 16384; i = i + 1) rom[i] = 8'hFF;
        for (i = 0; i < 27; i = i + 1) rom[16'h2000 + i] = PROG[8 * (26 - i) +: 8];
        for (i = 0; i < 3; i = i + 1) begin rom[16'h3FFA + 2 * i] = 8'h00; rom[16'h3FFB + 2 * i] = 8'hE0; end
        #200 sys_rst = 0;
        cwr(17'h0B0, 0);
        repeat (8) @(posedge sys_clk);
        for (i = 0; i < 16384; i = i + 1) dma(1, 1, (i < 8192 ? 16'h4000 : 16'h0000) + i, rom[i], q);
        sense_pin = 0; rd_pin = 1;
        repeat (20) @(posedge sys_clk);
        reset_req = 0;
        wait (!running); wait (running);        // the machine's reset lasts 1,000,000 TED clocks, 35 ms
        #100000;
        check("T1 no external datasette, READ high", 0, 0);
        cwr(17'h0B2, 8'h13); sense_pin = 1;
        check("T2 datasette, PLAY not pressed, READ high", 0, 0);
        sense_pin = 0;
        check("T3 PLAY pressed, READ high", 1, 1);
        rd_pin = 0;
        check("T3 PLAY pressed, READ low", 0, 1);
        rd_pin = 1;
        check("T3 PLAY pressed, READ high", 1, 1);
        rd_pin = 0;
        check("T3 PLAY pressed, READ low", 0, 1);
        rd_pin = 1; sense_pin = 1;
        check("T4 PLAY released, READ high", 0, 0);
        if (fails == 0) $display("PASS tb_c264_tape"); else $display("FAILED tb_c264_tape");
        $finish;
    end
endmodule
