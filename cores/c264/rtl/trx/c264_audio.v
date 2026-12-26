// T90: the TED's digital sound (16 bit signed, the sum of both voices' DAC level at the TED clock rate, ted.v digi_sound)
// into 24 bit samples of the host's audio clock: averaged over 656 sys_clk (48.06 kHz), the DC level taken out by a slow
// tracker (so a silent TED is exactly 0 and the host's mixer sees no step), scaled to the 24 bit range and handed to mclk
// by a toggle (stable for 656 clocks, mclk reads it two clocks after the toggle). The pause mutes: the next samples are
// exactly 0 and the tracker stands. Mono. Written for this project (TREX), no upstream code.
// T369: with the SID card on (sid_on) the TED is halved and the SID is added at the level the C64 and C128 cores give it (20 bit x 16): both TED voices at volume 8
// (+-4.7 M at 433 Hz, with the TED tracker's droop) and three full SID voices (+-2.94 M) stay below 24 bit full scale (8.39 M); what is louder (DigiBlaster and a resonant filter on top) saturates.
// The SID's DC tracker has its corner at 7.5 Hz (the TED's: 30 Hz). With the card off the samples are the TED's as before.
`timescale 1ns / 1ps
module c264_audio (
    input  wire               clk,
    input  wire signed [15:0] a_in,
    input  wire signed [19:0] sid_in,
    input  wire               sid_on,
    input  wire               mute,
    input  wire               mclk,
    output reg  signed [23:0] audio_l = 24'sd0,
    output reg  signed [23:0] audio_r = 24'sd0
);
    reg signed [27:0] acc = 28'sd0;                 // 656 x +-32768 = +-21.5 M
    reg [9:0]  cnt = 10'd0;
    reg signed [27:0] dc = 28'sd0;                  // the average that the tracker follows (same scale as acc)
    reg signed [23:0] smp = 24'sd0;
    reg        tgl = 1'b0;
    (* ASYNC_REG = "TRUE" *) reg [2:0] t_s = 3'b000;
    wire signed [27:0] a_ext = {{12{a_in[15]}}, a_in};
    wire signed [27:0] acc_n = acc + a_ext;
    wire signed [27:0] diff  = acc_n - dc;
    // sample = (acc - dc) * 400 / 256, i.e. (avg - dc/656) * 1024. The TED's loudest level is both voices at volume 8 = 2 x 8191
    // (ted.v GAIN = 2, a unipolar 0..16382), so +-8191 around its mean -> +-8.39 M (24 bit full scale); one voice at volume 8 is
    // half of that (the VC-20 core's full swing is +-5 M)
    wire signed [35:0] scaled = (diff <<< 8) + (diff <<< 7) + (diff <<< 4);
    wire signed [35:0] s8 = scaled >>> 8;
    // the SID: the same average; sample = avg x 16 = sum x 25 / 1024 (656 x 1.0006)
    reg signed [29:0] sacc = 30'sd0;
    reg signed [40:0] sdc = 41'sd0;                 // the tracker, 10 fraction bits
    wire signed [29:0] sacc_n = sacc + {{10{sid_in[19]}}, sid_in};
    wire signed [30:0] sdiff  = {sacc_n[29], sacc_n} - sdc[40:10];
    wire signed [35:0] sx     = {{5{sdiff[30]}}, sdiff};
    wire signed [35:0] sscl   = (sx <<< 4) + (sx <<< 3) + sx;
    wire signed [35:0] mix    = sid_on ? (s8 >>> 1) + (sscl >>> 10) : s8;
    wire signed [23:0] sat = (mix > 36'sd8388607) ? 24'sh7FFFFF : (mix < -36'sd8388608) ? 24'sh800000 : mix[23:0];
    always @(posedge clk) begin
        if (cnt == 10'd655) begin
            cnt <= 10'd0;
            acc <= 28'sd0;
            sacc <= 30'sd0;
            if (!sid_on) sdc <= 41'sd0;
            else if (!mute) sdc <= sdc + {{10{sdiff[30]}}, sdiff};
            if (mute) begin
                smp <= 24'sd0;
            end else begin
                smp <= sat;
                dc  <= dc + (diff >>> 8);
            end
            tgl <= ~tgl;
        end else begin
            cnt <= cnt + 10'd1;
            acc <= acc_n;
            sacc <= sacc_n;
        end
    end
    always @(posedge mclk) begin
        t_s <= {t_s[1:0], tgl};
        if (t_s[2] != t_s[1]) begin
            audio_l <= smp;
            audio_r <= smp;
        end
    end
endmodule
