// The SID card of the C264 with a real SID in one of the board's sockets instead of the emulated one: the card's address decoder in front of sid_sockets.v
// (cores/common/sid_sockets), as c264_sid.sv decodes for the reDIP-SID. Written for this project.
//   route b1:0  the card's SID: 0 none (the emulated card or nothing), 1 socket 1, 2 socket 2
//         b2    a second SID with an address of its own; the first is then at $FD40 (and $D400 when amask has it)
//         b3    0 the second SID is socket 2's chip, 1 the second SID of the dual chip in socket 1 (SLOT_SID_ADDR high)
//         b4    the second SID's address: 0 $FE80-$FE9F, 1 $D420-$D43F (writes only, as at $D400)
// The CPU's data phase starts when MUX falls (strobe) and ends eight TED clocks later: the TED clock rests while wait_i says that a chip has not answered yet.
`timescale 1ns / 1ps
module c264_sock (
    input  wire [4:0]  route,
    input  wire [2:0]  amask,               // c264_core.v sid_amask: b0 $FD40, b1 $FE80, b2 writes at $D400
    input  wire [15:0] a,
    input  wire        rnw,
    input  wire        aec,
    input  wire        strobe,
    input  wire [7:0]  din,
    output wire [7:0]  dout,                // $FF when no socket answers (the bus is a wired AND)
    output wire        req,
    output wire [1:0]  req_sel,
    output wire        req_a,
    output wire        req_we,
    output wire [4:0]  req_reg,
    output wire [7:0]  req_d,
    input  wire [7:0]  rd_data
);
    wire on  = route[1:0] != 2'b00;
    wire two = route[2];
    wire r_fd = (a[15:5] == 11'b1111_1101_010);                     // $FD40
    wire r_fe = (a[15:5] == 11'b1111_1110_100);                     // $FE80
    wire r_d4 = (a[15:5] == 11'b1101_0100_000) & ~rnw;              // $D400
    wire r_d5 = (a[15:5] == 11'b1101_0100_001) & ~rnw;              // $D420
    wire hit1 = two ? (r_fd | (amask[2] & r_d4)) : ((amask[0] & r_fd) | (amask[1] & r_fe) | (amask[2] & r_d4));
    wire hit2 = two & (route[4] ? r_d5 : r_fe);
    wire sel  = on & aec & (hit1 | hit2);
    assign dout    = (sel & rnw) ? rd_data : 8'hFF;
    assign req     = sel & strobe;
    assign req_sel = hit2 ? (route[3] ? 2'b01 : 2'b10) : route[1:0];
    assign req_a   = hit2 & route[3];
    assign req_we  = ~rnw;
    assign req_reg = a[4:0];
    assign req_d   = din;
endmodule
