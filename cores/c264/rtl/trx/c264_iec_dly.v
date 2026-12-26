// The time a real 1541 takes between the serial bus and its CPU, and back (#527), for the built-in drive, whose VIA (via6522.vhd) sees a line one clock
// before the end of the drive's read cycle and drives it one clock after a write.
//   N_IN   the 6522 takes its port pins when phi2 rises, half a 1 MHz cycle before the CPU has them: 50 clocks of 100 MHz = 500 ns
//   N_OUT  the 6522's output delay, the bus driver, the line and the computer's input: 25 clocks = 250 ns
// Loaders without a handshake per bit pair are written to that time. The one of "+4 Mania Forever" polls ATN every 7 us and puts out a pair every 8 us; the
// Plus/4 samples 22, 29, 36 and 43 cycles after it releases ATN. The first and the last sample are right for every phase of the poll only while the round trip
// is 0.81 to 1.49 us (PAL). Without this delay it is about 0.2 us and about every tenth byte is wrong (tb_c264_drive.v).
// Both counts 0 = wires.
`timescale 1ns / 1ps
module c264_iec_dly #(
    parameter integer N_IN  = 50,
    parameter integer N_OUT = 25
) (
    input  wire clk,                                    // the drive's clock, 100 MHz
    input  wire bus_atn, bus_clk, bus_data,             // the bus as iec_bus.v gives it to the drive (1 = high)
    output wire drv_atn_i, drv_clk_i, drv_data_i,       // to the drive
    input  wire drv_clk_o, drv_data_o,                  // from the drive (0 = pulls the line)
    output wire bus_clk_o, bus_data_o                   // to iec_bus.v
);
    generate
        if (N_IN == 0) begin : in0
            assign {drv_atn_i, drv_clk_i, drv_data_i} = {bus_atn, bus_clk, bus_data};
        end else begin : ind
            reg [N_IN-1:0] a = {N_IN{1'b1}}, c = {N_IN{1'b1}}, d = {N_IN{1'b1}};
            always @(posedge clk) begin
                a <= {a[N_IN-2:0], bus_atn};
                c <= {c[N_IN-2:0], bus_clk};
                d <= {d[N_IN-2:0], bus_data};
            end
            assign {drv_atn_i, drv_clk_i, drv_data_i} = {a[N_IN-1], c[N_IN-1], d[N_IN-1]};
        end
        if (N_OUT == 0) begin : out0
            assign {bus_clk_o, bus_data_o} = {drv_clk_o, drv_data_o};
        end else begin : outd
            reg [N_OUT-1:0] c = {N_OUT{1'b1}}, d = {N_OUT{1'b1}};
            always @(posedge clk) begin
                c <= {c[N_OUT-2:0], drv_clk_o};
                d <= {d[N_OUT-2:0], drv_data_o};
            end
            assign {bus_clk_o, bus_data_o} = {c[N_OUT-1], d[N_OUT-1]};
        end
    endgenerate
endmodule
