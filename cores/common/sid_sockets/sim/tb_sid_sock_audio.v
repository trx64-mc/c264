// SPDX-License-Identifier: GPL-3.0-or-later
// sid_sock_audio.v against a model of the codec's ADC (24 bit I2S, slave of BCLK and LRCK, MSB one BCLK after the LRCK edge, SDO 30 ns after BCLK falls): at every frame's
// end the output is, to the bit, the core's sound plus the pair of the frame times the gains, with saturation.
`timescale 1ns / 1ps
module tb_sid_sock_audio;
    reg mclk = 0; always #40.69 mclk = ~mclk;
    reg [7:0] c = 0; reg bclk = 0, lrck = 0;                 // BCLK = MCLK / 4, LRCK = MCLK / 256
    always @(posedge mclk) begin c <= c + 8'd1; bclk <= c[1]; if (c[1:0] == 2'b11) lrck <= (c + 8'd1) >> 7; end
    integer f = 0, pos = 0; reg lr_p = 0, sdo = 0; reg [23:0] word;
    integer amp = 24'h111111;
    function signed [23:0] sl(input integer n); sl = 24'sh400000 + n * 24'sh1111; endfunction
    function signed [23:0] sr(input integer n); sr = -24'sh300000 + n * 24'sh0777; endfunction
    always @(negedge bclk) begin
        if (lrck !== lr_p) begin pos = 0; if (!lrck) f = f + 1; end else pos = pos + 1;
        lr_p = lrck; word = lrck ? sr(f) : sl(f);
        #30 sdo <= (pos >= 1 && pos <= 24) ? word[24 - pos] : 1'b1;
    end
    reg [31:0] gains = 0; reg mute = 0; reg signed [23:0] in_l = 0, in_r = 0; wire signed [23:0] ol, orr;
    sid_sock_audio dut (.mclk(mclk), .bclk(bclk), .lrck(lrck), .sdo(sdo), .gains(gains), .mute(mute), .in_l(in_l), .in_r(in_r), .out_l(ol), .out_r(orr));
    function signed [23:0] sat(input signed [40:0] v); sat = v > 41'sd8388607 ? 24'sh7FFFFF : v < -41'sd8388608 ? 24'sh800000 : v[23:0]; endfunction
    function signed [23:0] mix(input signed [23:0] in, input [7:0] ga, input [7:0] gb);
        reg signed [40:0] a, b, t; reg signed [23:0] m;
        begin a = sl(f); b = sr(f); t = a * $signed({33'd0, ga}) + b * $signed({33'd0, gb}); m = mute ? 24'sd0 : sat(t >>> 7); t = m; a = in; mix = sat(t + a); end
    endfunction
    integer n = 0, bad = 0, seen = 0, phase = 0, nsat = 0;
    always @(posedge mclk) if (c == 8'd252) begin            // before the frame's end, where i2s_out takes the pair
        seen <= seen + 1;
        if (seen > 2) begin
            n = n + 1;
            if (ol == 24'sh7FFFFF || orr == 24'sh800000) nsat = nsat + 1;
            if (ol !== mix(in_l, gains[15:8], gains[31:24]) || orr !== mix(in_r, gains[7:0], gains[23:16])) begin
                bad = bad + 1; if (bad < 6) $display("FAIL phase %0d frame %0d: %h %h, wanted %h %h", phase, f, ol, orr, mix(in_l, gains[15:8], gains[31:24]), mix(in_r, gains[7:0], gains[23:16]));
            end
        end
    end
    task ph(input integer p, input [31:0] g, input m, input signed [23:0] l, input signed [23:0] r);
        begin @(posedge mclk); phase = p; gains = g; mute = m; in_l = l; in_r = r; seen = 0; repeat (40 * 256) @(posedge mclk); end
    endtask
    initial begin
        ph(1, 32'h80808080, 0, 0, 0);
        ph(2, {8'h80, 8'h20, 8'h40, 8'h10}, 0, 24'sh012345, -24'sh012345);
        ph(3, 32'h00FF_FF00, 0, 24'sh500000, -24'sh500000);
        ph(4, 32'hFFFFFFFF, 0, 24'sh7FFFFF, 24'sh800000);
        ph(5, 32'h80808080, 1, 24'sh123456, -24'sh123456);
        ph(6, 32'h00000000, 0, 24'sh0ABCDE, 24'sh7FFFFF);
        ph(7, {8'h4F, 8'hF3, 8'hF3, 8'h4F}, 0, 24'sh000001, -24'sh000001);
        $display("%0d frames, %0d wrong, %0d at full scale", n, bad, nsat);
        if (bad == 0 && n > 230 && nsat > 40) $display("PASS tb_sid_sock_audio"); else $display("FAILED tb_sid_sock_audio");
        $finish;
    end
endmodule
