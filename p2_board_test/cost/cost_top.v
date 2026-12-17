// cost_top.v - Test T3: hardware cost of the three index-hash variants
//
//   VARIANT 0  fixed     : published GF(2) map hard-wired (today's TLB, no defence)
//   VARIANT 1  linear    : secret 8x27 matrix in a key register, no offset
//   VARIANT 2  affine    : secret matrix + 8-bit XOR offset (our design)
//
// Inputs and outputs are registered so the timing analyser measures the real
// register-to-register path through the hash. All I/O except the clock are
// VIRTUAL pins (see the .qsf): this design is for compile reports only and is
// never programmed onto the board.
`timescale 1ns/1ps
module cost_top #(parameter VARIANT = 2) (
    input  wire          clk,
    input  wire [26:0]   va_in,       // VA[46:20]
    input  wire [223:0]  key_in,      // {offset, row7..row0}
    input  wire          key_we,      // load a new key (re-key)
    output wire [7:0]    set_out
);
    localparam W = 27;

    // published map: row r takes VA bits 20+r+8j  ->  va_hi bits r+8j
    function [8*W-1:0] published_rows(input dummy);
        integer r, j;
        begin
            published_rows = 0;
            for (r = 0; r < 8; r = r + 1)
                for (j = 0; r + 8*j < W; j = j + 1)
                    published_rows[r*W + r + 8*j] = 1'b1;
        end
    endfunction
    localparam [8*W-1:0] PUB = published_rows(0);

    reg [W-1:0] va_r;
    always @(posedge clk) va_r <= va_in;

    wire [8*W-1:0] rows;
    wire [7:0]     offset;
    generate
        if (VARIANT == 0) begin : g_fixed
            assign rows = PUB;
            assign offset = 8'h00;
        end else begin : g_keyed
            reg [8*W-1:0] row_r;
            always @(posedge clk) if (key_we) row_r <= key_in[8*W-1:0];
            assign rows = row_r;
            if (VARIANT == 1) begin : g_lin
                assign offset = 8'h00;
            end else begin : g_aff
                reg [7:0] off_r;
                always @(posedge clk) if (key_we) off_r <= key_in[8*W+7:8*W];
                assign offset = off_r;
            end
        end
    endgenerate

    keyed_index #(.W(W)) u_idx (.clk(clk), .va_hi(va_r), .rows(rows), .offset(offset), .set_idx(set_out));
endmodule
