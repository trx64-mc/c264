// The whole C264 core with the built-in drive behind it as in layer2_c264.v: c264_core, iec_bus.v, c264_iec_dly.v and Gideon's mm_drive (both CPUs, VIAs, GCR)
// with a DDR2 model on the drive's memory port. run_drive.sh builds and runs it.
// Link test (#527, default): own programs for both CPUs (drv_image.py) move bytes the way the loader of "+4 Mania Forever" does, two bits every 8 us of the drive
// against a sample every 7 cycles of the computer, started by the release of ATN, which the drive polls every 7 us. Checked for every sample of N bytes:
//   L1 CLK in and DATA in are the pair the drive sent   L2 the other six bits of $01 read 0 with no datasette (such loaders index a table with $01)
// +NTSC runs it as an NTSC machine. With +PRG=hex it is a local viewer for real software: ROMs (+KERNAL +BASIC), a 1541 ROM and a disk (drv_image.py disk), the PRG
// put at $1001 and started with RUN, a picture, the RAM and the machine's state every +SHOT ms up to +MS.
`timescale 1ns / 1ps
module tb_c264_drive;
`ifdef DLY_IN
    localparam integer N_IN = `DLY_IN, N_OUT = `DLY_OUT;
`endif
    reg sys_clk = 0, cpu_clk = 0, mclk = 0, ui_clk = 0;
    always #15.859 sys_clk = ~sys_clk;
    always #5 cpu_clk = ~cpu_clk;
`ifdef VIEW                                         // fewer clock edges: real software takes simulated seconds
    always #500 mclk = ~mclk;
    always @* ui_clk = cpu_clk;
`else
    always #40.69 mclk = ~mclk;
    always #6.667 ui_clk = ~ui_clk;
`endif

    reg sys_rst = 1, cpu_rst = 1, reset_req = 1;
    reg dma_req_tgl = 0, dma_we = 0, dma_rom = 0;
    reg [15:0] dma_addr = 0;
    reg [7:0] dma_wdata = 0;
    wire dma_done_tgl;
    wire [7:0] dma_rdata;
    wire win_use, win_rom, win_we;
    wire [15:0] win_addr;
    wire [7:0] win_wd, ram_rdata;
    reg cw_we = 0, cw_re = 0;
    reg [16:0] cw_addr = 0;
    reg [7:0] cw_wdata = 0;
    wire [7:0] cw_rdata;
    wire atn_o, clk_o, data_o, atn_i, clk_i, data_i;
    wire [26:0] e_addr;
    wire e_en, e_wdf_wren;
    wire [127:0] e_wdf_data;
    c264_core dut (
        .sys_clk(sys_clk), .sys_rst(sys_rst), .cpu_clk(cpu_clk), .mclk(mclk), .ui_clk(ui_clk), .ui_rst(1'b0),
        .reset_req(reset_req), .halt_req(1'b0), .halted(), .running(),
        .keys(64'd0), .joy1(5'd0), .joy2(5'd0), .restore(1'b0),
        .tp_read_pin(1'b1), .tp_sense_pin(1'b1), .tp_motor_on(), .tp_write(), .tp_pin(),
        .iec_atn_i(atn_i), .iec_clk_i(clk_i), .iec_data_i(data_i), .iec_atn_o(atn_o), .iec_clk_o(clk_o), .iec_data_o(data_o),
        .dma_req_tgl(dma_req_tgl), .dma_addr(dma_addr), .dma_we(dma_we), .dma_wdata(dma_wdata), .dma_rom(dma_rom),
        .dma_done_tgl(dma_done_tgl), .dma_rdata(dma_rdata), .dbg_busy(1'b0),
        .win_port_use(win_use), .win_port_addr(win_addr), .win_port_rom(win_rom), .win_port_we(win_we), .win_port_wdata(win_wd),
        .port_req(win_use), .port_addr(win_addr), .port_rom(win_rom), .port_we(win_we), .port_wdata(win_wd), .ram_rdata(ram_rdata),
        .pix_color(), .pix_x(), .pix_y(), .audio_l(), .audio_r(),
        .cpu_rst(cpu_rst), .adc_bclk(1'b0), .adc_lrck(1'b0), .adc_sdo(1'b0), .sk_d_i(8'hFF),
        .cw_we(cw_we), .cw_re(cw_re), .cw_addr(cw_addr), .cw_wdata(cw_wdata), .cw_rdata(cw_rdata), .cw_ack(), .cw_irq(),
        .px_we(), .px_re(), .px_rdata(8'd0), .px_ev_vsync(1'b0), .px_ev_flip(1'b0),
        .build(32'd0), .ddr_cal(64'd0), .dbg_re(1'b0), .dbg_addr(12'd0), .j_rdata(), .j_rvalid(),
        .e_addr(e_addr), .e_cmd(), .e_en(e_en), .e_rdy(1'b1), .e_wdf_data(e_wdf_data), .e_wdf_mask(), .e_wdf_wren(e_wdf_wren));

    wire b_atn, b_clk, b_data, d_atn, d_clk, d_data, r_clk, r_data, o_clk, o_data;
    iec_bus iec (
        .clk(sys_clk), .c64_atn_o(atn_o), .c64_clk_o(clk_o), .c64_data_o(data_o), .c64_atn_i(atn_i), .c64_clk_i(clk_i), .c64_data_i(data_i),
        .cpu_clk(cpu_clk), .drv_clk_o(o_clk), .drv_data_o(o_data), .drv_atn_i(b_atn), .drv_clk_i(b_clk), .drv_data_i(b_data),
        .port_off(1'b0), .port_atn_i(1'b0), .port_clk_i(1'b0), .port_data_i(1'b0), .port_atn_o(), .port_clk_o(), .port_data_o());
    c264_iec_dly
`ifdef DLY_IN
        #(.N_IN(N_IN), .N_OUT(N_OUT))
`endif
    dly (
        .clk(cpu_clk), .bus_atn(b_atn), .bus_clk(b_clk), .bus_data(b_data), .drv_atn_i(d_atn), .drv_clk_i(d_clk), .drv_data_i(d_data),
        .drv_clk_o(r_clk), .drv_data_o(r_data), .bus_clk_o(o_clk), .bus_data_o(o_data));

    // the drive's ticks from 100 MHz: 16, 4 and 0.001 MHz
    reg [6:0] ta = 0;
    reg [1:0] t4 = 0;
    reg [16:0] tk = 0;
    reg tick16 = 0, tick4 = 0, tick1k = 0;
    always @(posedge cpu_clk) begin
        tick16 <= ta >= 84; ta <= ta >= 84 ? ta - 84 : ta + 16;
        tick4 <= ta >= 84 && t4 == 3;
        if (ta >= 84) t4 <= t4 + 1;
        tick1k <= tk == 99999; tk <= tk == 99999 ? 0 : tk + 1;
    end
    reg io_we = 0;
    reg [23:0] io_addr = 0;
    reg [7:0] io_wd = 0;
    wire dp_req, dp_we;
    wire [25:0] dp_addr;
    wire [31:0] dp_wdata;
    wire [3:0] dp_be;
    reg dp_done = 0;
    reg [127:0] dp_rdata = 0;
    c264_drive_sim drv (
        .clock(cpu_clk), .reset(cpu_rst), .tick_16MHz(tick16), .tick_4MHz(tick4), .tick_1kHz(tick1k), .io_write(io_we), .io_addr(io_addr), .io_wdata(io_wd),
        .dp_req_tgl(dp_req), .dp_addr(dp_addr), .dp_we(dp_we), .dp_wdata(dp_wdata), .dp_be(dp_be), .dp_done_tgl(dp_done), .dp_rdata(dp_rdata),
        .iec_atn_i(d_atn), .iec_clk_i(d_clk), .iec_data_i(d_data), .iec_clk_o(r_clk), .iec_data_o(r_data));

    // the drive's DDR2: 512 KB from its RAM base on, an answer after 30 clocks of 150 MHz
    reg [7:0] dmem [0:524287];
    wire [25:0] dofs = {dp_addr[24:0], 1'b0} - 26'h0EE0000;
    reg [5:0] dwait = 0;
    integer di;
    always @(posedge ui_clk) begin
        if (dp_req != dp_done) begin
            dwait <= dwait + 1;
            if (dwait == 30) begin
                dwait <= 0;
                if (dp_we) begin for (di = 0; di < 4; di = di + 1) if (dp_be[di]) dmem[{dofs[18:2], 2'b00} + di] <= dp_wdata[8 * di +: 8]; end
                else for (di = 0; di < 16; di = di + 1) dp_rdata[8 * di +: 8] <= dmem[{dofs[18:4], 4'h0} + di];
                dp_done <= dp_req;
            end
        end
    end
    reg [127:0] ddr [0:262143];                     // the frame buffers
    always @(posedge ui_clk) if (e_en) ddr[((e_addr >> 3) - 27'h1D0000) & 18'h3FFFF] <= e_wdf_data;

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
    task load_rom(input integer sel);
        integer j;
        begin
            cwr(17'h0B0, sel);
            repeat (8) @(posedge sys_clk);
            for (j = 0; j < 16384; j = j + 1) dma(1, 1, (j < 8192 ? 16'h4000 : 16'h0000) + j, rom[j], q);
        end
    endtask
    task wr(input [15:0] a, input [7:0] d); begin dma(0, 1, a, d, q); end endtask

    // ---- the link test: the CPU's writes to $0200-$0203
    integer n = 600, got = 0, badpair [0:3], badrest = 0, badbytes = 0, k;
    reg link = 0, bad = 0;
    reg [7:0] want;
    wire [15:0] wa = dut.cpu_addr;
    wire [7:0] wd = dut.cpu_data;
    always @(posedge sys_clk) if (link && dut.ted_en && dut.cpuenable && !dut.rnw && wa[15:2] == 14'h0080) begin
        want = got * 167 + 13;                      // drv_image.py data()
        k = wa[1:0];
        if (wd[7:6] != want[7 - 2 * k -: 2]) begin badpair[k] = badpair[k] + 1; bad = 1; end
        if (wd[5:0] != 0) begin badrest = badrest + 1; if (badrest == 1) $display("     $01 read %02x", wd); end
        if (k == 3) begin got = got + 1; if (bad) badbytes = badbytes + 1; bad = 0; end
    end

    reg [23:0] regs [0:1023];
    reg [8:0] prg [0:65535];
    reg [8*200-1:0] f, outp;
    integer i, ms, shot, t, fails = 0;
    task picture(input integer at);
        integer fd, x, y;
        reg [127:0] w;
        reg [15:0] p;
        begin
            cwr(17'h0C0, 0);
            @(posedge cpu_clk); cw_addr <= 17'h0C0; cw_re <= 1; @(posedge cpu_clk); cw_re <= 0; #1;
            fd = $fopen($sformatf("%0s_%06d.ppm", outp, at), "wb");
            $fwrite(fd, "P6\n384 288\n255\n");
            for (y = 0; y < 288; y = y + 1)
                for (x = 0; x < 384; x = x + 1) begin
                    w = ddr[cw_rdata[1:0] * 65536 + y * 48 + x / 8];
                    p = w >> ((x % 8) * 16);
                    $fwrite(fd, "%c%c%c", {p[15:11], p[15:13]}, {p[10:5], p[10:9]}, {p[4:0], p[4:2]});
                end
            $fclose(fd);
        end
    endtask
    initial begin
        for (i = 0; i < 4; i = i + 1) badpair[i] = 0;
        for (i = 0; i < 1024; i = i + 1) regs[i] = 24'hFFFFFF;
        for (i = 0; i < 524288; i = i + 1) dmem[i] = 8'h00;
        if (!$value$plusargs("OUT=%s", outp)) outp = "drive";
        if (!$value$plusargs("DRVMEM=%s", f)) f = "drvmem.hex";
        $readmemh(f, dmem);
        if (!$value$plusargs("DRVREGS=%s", f)) f = "drvregs.hex";
        $readmemh(f, regs);
        if (!$value$plusargs("KERNAL=%s", f)) f = "kernal.hex";
        $readmemh(f, rom);
        #200 sys_rst = 0; cpu_rst = 0;
        load_rom(0);
        if ($value$plusargs("BASIC=%s", f)) begin $readmemh(f, rom); load_rom(1); end
        cwr(17'h0A1, 1); cwr(17'h0A2, 1); cwr(17'h0A5, $test$plusargs("NTSC") ? 1 : 0);
        for (i = 0; i < 1024 && regs[i] != 24'hFFFFFF; i = i + 1) begin
            @(posedge cpu_clk); io_addr <= regs[i][23:8]; io_wd <= regs[i][7:0]; io_we <= 1;
            @(posedge cpu_clk); io_we <= 0; repeat (3) @(posedge cpu_clk);
        end
        repeat (20) @(posedge sys_clk);
        link = !$test$plusargs("PRG");
        reset_req = 0;
        if (link) begin
            if ($value$plusargs("N=%d", n)) ;
            fork : lk
                begin wait (got >= n); disable lk; end
                begin #3000000000.0; $display("FAIL the programs stopped after %0d bytes", got); fails = fails + 1; disable lk; end
            join
            $display("     %0s: %0d bytes, wrong pairs per sample %0d %0d %0d %0d", $test$plusargs("NTSC") ? "NTSC" : "PAL", got, badpair[0], badpair[1], badpair[2], badpair[3]);
            if (badbytes == 0) $display("ok   L1 every pair arrives as sent"); else begin $display("FAIL L1 %0d of %0d bytes are wrong", badbytes, got); fails = fails + 1; end
            if (badrest == 0) $display("ok   L2 bits 5-0 of $01 read 0"); else begin $display("FAIL L2 bits 5-0 of $01 were not 0 in %0d samples", badrest); fails = fails + 1; end
            if (fails == 0) $display("PASS tb_c264_drive"); else $display("FAILED tb_c264_drive");
            $finish;
        end
        // ---- the viewer
        if (!$value$plusargs("MS=%d", ms)) ms = 20000;
        if (!$value$plusargs("SHOT=%d", shot)) shot = 1000;
        #(2800 * 1000000.0);                        // the drive's own test of RAM and ROM takes longer than the 264's start
        for (i = 0; i < 65536; i = i + 1) prg[i] = 9'h1FF;
        if ($value$plusargs("PRG=%s", f)) $readmemh(f, prg);
        for (i = 0; i < 65536 && prg[i] != 9'h1FF; i = i + 1) wr(16'h1001 + i, prg[i][7:0]);
        for (t = 0; t < 6; t = t + 2) begin wr(16'h2D + t, (16'h1001 + i) & 8'hFF); wr(16'h2E + t, (16'h1001 + i) >> 8); end
        wr(16'h0527, 8'h52); wr(16'h0528, 8'h55); wr(16'h0529, 8'h4E); wr(16'h052A, 8'h0D); wr(16'h00EF, 8'd4);
        for (t = shot; t <= ms; t = t + shot) begin
            #(shot * 1000000.0);
            picture(t);
            $writememh($sformatf("%0s_%06d.ram", outp, t), dut.mem.ram.mem);
            $display("ms %0d frames %0d bus %04x data %02x drive at %04x atn %b clk %b data %b", t, dut.frames, dut.c16_addr, dut.c16_data, drv.drv.i_drive.i_cpu.cpu_addr[15:0], d_atn, d_clk, d_data);
            $fflush;
        end
        $finish;
    end
endmodule
