// SPDX-License-Identifier: GPL-3.0-or-later
// The sound of the SID sockets: the codec's ADC (AUDIO_SDO, 24 bit I2S, our BCLK and LRCK, MSB one BCLK after the LRCK edge) times the four gains of sid_sockets.v, added to
// the core's own sound with saturation. After sock_audio.v and the sum in top.v of TRX64 Ultimate; framed by bclk and lrck instead of the I2S counter. ADC left is socket 1,
// right socket 2 (the reference's assignment, not proven with a chip that uses one socket only). mute (any clock): the sockets add nothing. Everything runs in mclk.
`timescale 1ns / 1ps
module sid_sock_audio (
    input  wire               mclk,
    input  wire               bclk, lrck, sdo,
    input  wire        [31:0] gains,        // {S2 L, S2 R, S1 L, S1 R}, $80 = 0 dB, quasi-static
    input  wire               mute,
    input  wire signed [23:0] in_l, in_r,
    output reg  signed [23:0] out_l = 24'sd0,
    output reg  signed [23:0] out_r = 24'sd0
);
    (* ASYNC_REG = "TRUE" *) reg [32:0] cfg_1 = 33'd0, cfg_2 = 33'd0;
    always @(posedge mclk) begin
        cfg_1 <= {mute, gains};
        cfg_2 <= cfg_1;
    end
    // ---- the receiver: the bit is taken at BCLK's rising edge, the pad registered one mclk before
    reg        sdo_q = 1'b0, bclk_q = 1'b0, lr_q = 1'b0;
    reg [4:0]  pos = 5'd0;
    reg [22:0] sh = 23'd0;
    reg signed [23:0] adc_l = 24'sd0, adc_r = 24'sd0;
    reg [2:0]  st = 3'd0;                   // the mixer's step, 0 rests
    wire       edge_b = bclk & ~bclk_q;
    wire [4:0] pos_n = (lrck != lr_q) ? 5'd0 : pos + 5'd1;
    always @(posedge mclk) begin
        sdo_q <= sdo;
        bclk_q <= bclk;
        st <= (st == 3'd0 || st == 3'd6) ? 3'd0 : st + 3'd1;
        if (edge_b) begin
            lr_q <= lrck;
            pos <= pos_n;
            if (pos_n >= 5'd1 && pos_n <= 5'd24) sh <= {sh[21:0], sdo_q};
            if (pos_n == 5'd24) begin
                if (!lrck) adc_l <= {sh, sdo_q};
                else begin adc_r <= {sh, sdo_q}; st <= 3'd1; end
            end
        end
    end
    // ---- the mixer: four products through one multiplier: steps 1-4 choose (1, L), (2, L), (1, R), (2, R)
    reg  signed [23:0] a_sel = 24'sd0;
    reg         [7:0]  g_sel = 8'd0;
    reg  signed [32:0] prod = 33'sd0;
    reg  signed [33:0] acc = 34'sd0;
    reg  signed [23:0] sk_l = 24'sd0, sk_r = 24'sd0;
    wire signed [33:0] total = acc + prod;
    wire signed [33:0] shr = total >>> 7;
    wire               fits = shr[33:23] == 11'h000 || shr[33:23] == 11'h7FF;
    wire signed [23:0] sat = fits ? shr[23:0] : shr[33] ? 24'sh800000 : 24'sh7FFFFF;
    always @(posedge mclk) begin
        a_sel <= (st == 3'd2 || st == 3'd4) ? adc_r : adc_l;
        case (st)
            3'd1: g_sel <= cfg_2[15:8];
            3'd2: g_sel <= cfg_2[31:24];
            3'd3: g_sel <= cfg_2[7:0];
            default: g_sel <= cfg_2[23:16];
        endcase
        prod <= a_sel * $signed({1'b0, g_sel});
        if (st == 3'd3 || st == 3'd5) acc <= {prod[32], prod};
        if (st == 3'd4) sk_l <= sat;
        if (st == 3'd6) sk_r <= sat;
        if (cfg_2[32]) begin sk_l <= 24'sd0; sk_r <= 24'sd0; end
    end
    // ---- the sum
    wire signed [24:0] sum_l = {in_l[23], in_l} + {sk_l[23], sk_l};
    wire signed [24:0] sum_r = {in_r[23], in_r} + {sk_r[23], sk_r};
    always @(posedge mclk) begin
        out_l <= (sum_l[24] == sum_l[23]) ? sum_l[23:0] : sum_l[24] ? 24'sh800000 : 24'sh7FFFFF;
        out_r <= (sum_r[24] == sum_r[23]) ? sum_r[23:0] : sum_r[24] ? 24'sh800000 : 24'sh7FFFFF;
    end
endmodule
