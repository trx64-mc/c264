// T380 bench: with Frame follow Off the HDMI timing is the one of before. The generator of mono/host/hdmi_timing.v (FOLLOW 1, fol 0) beside the one this core had until 0.5.0
// (run_follow.sh takes it out of git as hdmi_timing_old and gives it T390 D1's vertical sync), clock by clock: every output, for the nine rows the application asks for, two frames and an align pulse in the second.
`timescale 1ns/1ps
module tb_c264_same (input wire clk, input wire rst, input wire [3:0] mode, input wire align, input wire tgl, output wire run, output wire [11:0] cx, output wire [10:0] cy, output reg bad);
    wire a_v, b_v, a_al, b_al, a_ce, b_ce, a_de, b_de, a_hs, b_hs, a_vs, b_vs, b_run;
    wire [23:0] a_rgb, b_rgb; wire [11:0] b_cx, a_ha, b_ha, a_x0, b_x0; wire [10:0] b_cy, a_va, b_va, a_y0, b_y0, a_sy, b_sy, a_ey, b_ey;
    wire [3:0] a_g, b_g, a_m, b_m; wire [6:0] a_vic, b_vic; wire [31:0] a_r, b_r; wire [12:0] a_sx, b_sx, a_fw, b_fw; wire [2:0] a_ph, b_ph;
    hdmi_timing #(.FOLLOW(1)) a (.clk(clk), .rst(rst), .mode(mode), .align(align), .valid(a_v), .aligned(a_al), .ce(a_ce), .rgb(a_rgb), .de(a_de), .hs(a_hs), .vs(a_vs), .cx(cx), .cy(cy), .running(run),
        .hact(a_ha), .vact(a_va), .xact0(a_x0), .yact0(a_y0), .gear(a_g), .vic(a_vic), .rate(a_r), .sx_e(a_sx), .fw_m1(a_fw), .sy_e(a_sy), .ey_e(a_ey), .ph_e(a_ph), .mode_q(a_m),
        .core_tgl(tgl), .fol(1'b0), .fol_st());
    hdmi_timing_old b (.clk(clk), .rst(rst), .mode(mode), .align(align), .valid(b_v), .aligned(b_al), .ce(b_ce), .rgb(b_rgb), .de(b_de), .hs(b_hs), .vs(b_vs), .cx(b_cx), .cy(b_cy), .running(b_run),
        .hact(b_ha), .vact(b_va), .xact0(b_x0), .yact0(b_y0), .gear(b_g), .vic(b_vic), .rate(b_r), .sx_e(b_sx), .fw_m1(b_fw), .sy_e(b_sy), .ey_e(b_ey), .ph_e(b_ph), .mode_q(b_m));
    wire moving = {a_v, a_al, a_ce, a_rgb, a_de, a_hs, a_vs, cx, cy, run, a_ph, a_m} != {b_v, b_al, b_ce, b_rgb, b_de, b_hs, b_vs, b_cx, b_cy, b_run, b_ph, b_m};
    wire static_ = {a_ha, a_va, a_x0, a_y0, a_g, a_vic, a_r, a_sx, a_fw, a_sy, a_ey} != {b_ha, b_va, b_x0, b_y0, b_g, b_vic, b_r, b_sx, b_fw, b_sy, b_ey};
    always @(posedge clk) bad <= moving || (run && static_);
endmodule
