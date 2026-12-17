`timescale 1ns/1ps
// keyed_index.v - keyed GF(2) set-index unit (Phase 1, ENCS5300 FPGA step)
//
// Hardware version of setMap.index() in akita/mem/vm/tlb/keyed.go:
//   set[r] = parity( VA[46:20] & row[r] )   for r = 0..7
//   set    = set ^ offset                   (affine offset, Phase Two fix)
//
// The hypervisor loads the 8 row masks and the 8-bit offset of a key
// (computed in software by keyedMap); the FPGA never runs splitmix64.
// Key 0 = the published hash, so the same unit also covers variant (a).
// One output register: +1 cycle latency, one lookup per clock.
module keyed_index #(
    parameter W = 27                 // VA[46:20]
) (
    input  wire           clk,
    input  wire [W-1:0]   va_hi,     // VA[46:20]
    input  wire [8*W-1:0] rows,      // row r = rows[r*W +: W]
    input  wire [7:0]     offset,
    output reg  [7:0]     set_idx
);
    reg [7:0] idx;
    integer r;
    always @* begin
        for (r = 0; r < 8; r = r + 1)
            idx[r] = ^(va_hi & rows[r*W +: W]);   // 27-input AND-XOR tree
    end

    always @(posedge clk)
        set_idx <= idx ^ offset;
endmodule
