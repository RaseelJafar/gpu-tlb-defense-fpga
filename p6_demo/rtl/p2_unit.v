// p2_unit.v - Phase 6: the Phase 2 test (keyed set index vs akita, 9,496 vectors) as a unit.
// Same datapath, ROMs, pipeline and counters as p2_board_test/rtl/top_de1soc.v; the buttons,
// display and LEDs moved to top_p6.v. The vector ROM is 39 bits wide instead of 48
// ({key id 4, VA[46:20] 27, expected set 8}; the unused bits were 0), same data and order. Expected (normal): errors 0000, checked 2518,
// cycles 251D, signature 4F6B; SW9 fault: errors 0992, signature F438.
//
// Display value (24 bit, HEX5..HEX0), chosen by SW1:0 exactly as in Phase 2:
//   HEX5:HEX4 = key id of the first mismatch (FF = none), HEX3..HEX0 = SW1:0 counter
`timescale 1ns/1ps
module p2_unit #(
    parameter NV = 9496,
    parameter NK = 16
) (
    input  wire        clk,
    input  wire        start,        // one-cycle pulse
    input  wire        clear,        // level
    input  wire        fault_in,     // SW9 (synchronised)
    input  wire [1:0]  dsel,         // SW1:0
    output wire [23:0] shown,
    output wire [9:0]  leds,
    output wire        done,
    output wire        pass,
    output reg  [15:0] errors,
    output reg  [15:0] checked,
    output reg  [15:0] sig,
    output reg  [31:0] cycles,
    output reg  [7:0]  first_bad
);
    localparam W  = 27;
    localparam AW = 14;
    wire fault = fault_in;

    reg [38:0]      vrom [0:NV-1];   // {key_id 4, va_hi 27, expected 8}
    reg [8*W+7:0]   krom [0:NK-1];   // {offset, row7 .. row0}
    initial begin
        $readmemh("vectors/index_vectors39.hex", vrom);
        $readmemh("vectors/keys.hex",          krom);
        errors = 0; checked = 0; sig = 0; cycles = 0; first_bad = 8'hFF;
    end

    localparam S_IDLE = 2'd0, S_RUN = 2'd1, S_DRAIN = 2'd2, S_DONE = 2'd3;
    reg [1:0]    state = S_IDLE;
    reg [AW-1:0] addr  = 0;
    reg [2:0]    drain = 0;
    wire issue = (state == S_RUN);

    reg [38:0]    v1;            reg val1 = 0;
    reg [8*W+7:0] k2; reg [W-1:0] va2; reg [7:0] exp2; reg [7:0] kid2; reg val2 = 0;
    reg [7:0]     exp3, kid3;    reg val3 = 0;
    wire [7:0]    set_idx;

    always @(posedge clk) begin
        v1   <= vrom[addr];
        val1 <= issue;
        k2   <= krom[v1[38:35]];
        va2  <= v1[34:8];
        exp2 <= v1[7:0];
        kid2 <= {4'd0, v1[38:35]};
        val2 <= val1;
        exp3 <= exp2;
        kid3 <= kid2;
        val3 <= val2;
    end

    wire [8*W-1:0] rows   = fault ? (k2[8*W-1:0] & ~{{(8*W-1){1'b0}}, 1'b1}) : k2[8*W-1:0];
    wire [7:0]     offset = k2[8*W+7:8*W];
    keyed_index #(.W(W)) dut (.clk(clk), .va_hi(va2), .rows(rows), .offset(offset), .set_idx(set_idx));

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE; addr <= 0; drain <= 0;
            errors <= 0; checked <= 0; sig <= 0; cycles <= 0; first_bad <= 8'hFF;
        end else begin
            case (state)
                S_IDLE, S_DONE: if (start) begin
                    state <= S_RUN; addr <= 0;
                    errors <= 0; checked <= 0; sig <= 0; cycles <= 0; first_bad <= 8'hFF;
                end
                S_RUN: begin
                    cycles <= cycles + 1;
                    if (addr == NV-1) begin state <= S_DRAIN; drain <= 0; end
                    else addr <= addr + 1'b1;
                end
                S_DRAIN: begin
                    cycles <= cycles + 1;
                    drain  <= drain + 1'b1;
                    if (drain == 3'd4) state <= S_DONE;
                end
            endcase

            if (val3) begin
                checked <= checked + 1'b1;
                sig     <= {sig[14:0], sig[15]} ^ {8'h00, set_idx};
                if (set_idx != exp3) begin
                    if (errors != 16'hFFFF) errors <= errors + 1'b1;
                    if (first_bad == 8'hFF) first_bad <= kid3;
                end
            end
        end
    end

    reg [15:0] s16;
    always @* case (dsel)
        2'b00: s16 = errors;
        2'b01: s16 = checked;
        2'b10: s16 = cycles[15:0];
        default: s16 = sig;
    endcase
    assign shown = {first_bad, s16};

    assign done = (state == S_DONE);
    assign pass = done & (errors == 0);
    // LEDR as in Phase 2 (R7 heartbeat is added in the top)
    assign leds = {done & (errors != 0), fault, 1'b0, 4'b0000, done, (state == S_RUN) | (state == S_DRAIN), done & (errors == 0)};
endmodule
