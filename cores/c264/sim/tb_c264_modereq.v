// T380 bench: the register of Frame follow (mono/host/mode_req.v, as the application uses it): version 4, Off at power-up, On runs the rows 12..14 for a request of row 0..2 and leaves a 60 Hz
// row its number, both with a new start of the synthesizer and with fol_pix; 0x4F07 names the requested row either way; Off goes back.
`timescale 1ns/1ps
module tb_c264_modereq;
    reg cs = 0, c50 = 0, cp = 0;
    always #5 cs = ~cs;
    always #10 c50 = ~c50;
    always #3.4 cp = ~cp;
    reg we = 0; reg [14:0] addr = 0; reg [7:0] wd = 0;
    wire [7:0] rd; wire hit, vm_rst, fol; wire [3:0] vm, mp;
    reg [3:0] mq = 4'd2;
    always @(posedge cp) mq <= mp;                    // hdmi_timing takes the mode
    integer starts = 0, fails = 0;
    reg rq = 0;
    always @(posedge c50) begin rq <= vm_rst; if (vm_rst && !rq) starts = starts + 1; end
    mode_req dut (.clk_sys(cs), .we(we), .addr(addr), .wdata(wd), .rdata(rd), .rhit(hit), .clk50(c50), .c64_type(1'b0), .fam_v60(1'b0), .vm_mode(vm), .vm_rst(vm_rst), .clk_pix(cp), .mode_pix(mp),
        .fol_pix(fol), .fol_st(24'h051A51), .gt_ready(1'b1), .pix_locked(1'b1), .running(1'b1), .mode_q(mq), .av_mode(), .av_col(), .av_std());
    task wr(input [14:0] a, input [7:0] d); begin @(negedge cs); we = 1; addr = a; wd = d; @(negedge cs); we = 0; #1000; end endtask
    task is(input [14:0] a, input [7:0] want);
        begin @(negedge cs); addr = a; @(negedge cs); #1; if (!hit || rd !== want) begin fails = fails + 1; $display("FAIL %h reads %h (hit %b), want %h", a, rd, hit, want); end end
    endtask
    task state(input [3:0] row, input f, input integer n);
        if (vm !== row || mp !== row || fol !== f || starts != n) begin fails = fails + 1; $display("FAIL row %0d/%0d follow %b starts %0d, want %0d %b %0d", vm, mp, fol, starts, row, f, n); end
    endtask
    initial begin
        #1000;
        is(15'h4F05, 4); is(15'h4F0C, 0); is(15'h4F07, 2); state(2, 0, 0);
        wr(15'h4F02, 1); is(15'h4F0C, 1); is(15'h4F07, 2); state(14, 1, 1);
        wr(15'h4F00, 1); is(15'h4F07, 1); is(15'h4F09, 1); state(13, 1, 2);
        wr(15'h4F00, 0); is(15'h4F07, 0); state(12, 1, 3);
        wr(15'h4F00, 8); is(15'h4F07, 8); state(8, 1, 4);
        is(15'h4F0D, 8'h51); is(15'h4F0E, 8'h1A); is(15'h4F0F, 8'h05);
        wr(15'h4F02, 0); is(15'h4F0C, 0); is(15'h4F07, 8); state(8, 0, 5);
        wr(15'h4F00, 2); is(15'h4F07, 2); state(2, 0, 6);
        if (fails == 0) $display("PASS tb_c264_modereq"); else $display("FAIL tb_c264_modereq: %0d", fails);
        $finish;
    end
endmodule
