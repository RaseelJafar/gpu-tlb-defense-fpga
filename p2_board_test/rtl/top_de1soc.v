// top_de1soc.v - Phase 2 / Test T2: keyed_index running on the DE1-SoC FPGA
//
// The same 9,496 golden vectors that passed in simulation (T1) are stored in
// on-chip M10K memory. Press KEY0: the checker streams every vector through
// keyed_index (one per clock, 50 MHz) and compares with the value akita computed.
//
// Controls
//   KEY0  start a run (active low, debounced)
//   KEY1  clear results, back to idle
//   SW9   fault injection: clears row0 bit0 of every key (checker must catch it)
//   SW1:0 what HEX3..HEX0 show:
//           00 error count        (expect 0000; with SW9 = 1 expect 0992 = 2,450)
//           01 vectors checked    (expect 2518 = 9,496)
//           10 cycles for the run (expect 251D = 9,501 -> 190 us at 50 MHz)
//           11 signature of all produced set indices (expect 4F6B; F438 with SW9 = 1)
//   HEX5:HEX4  key id of the first mismatch (FF = none)
//
// LEDs: LEDR0 PASS, LEDR1 running, LEDR2 done, LEDR7 heartbeat,
//       LEDR8 fault injection on, LEDR9 FAIL
`timescale 1ns/1ps
module top_de1soc #(
    parameter NV      = 9496,      // number of vectors in vectors/index_vectors.hex
    parameter NK      = 16,        // number of keys in vectors/keys.hex
    parameter DB_BITS = 19         // debounce: 2^19 cycles = 10.5 ms at 50 MHz
) (
    input  wire       CLOCK_50,
    input  wire [3:0] KEY,
    input  wire [9:0] SW,
    output wire [9:0] LEDR,
    output wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5
);
    localparam W  = 27;
    localparam AW = 14;            // 2^14 = 16384 >= NV

    wire clk = CLOCK_50;

    // ---------------- inputs: synchronise + debounce ----------------
    reg [1:0] k0_s = 2'b11, k1_s = 2'b11, sw9_s = 2'b00;
    always @(posedge clk) begin
        k0_s  <= {k0_s[0],  KEY[0]};
        k1_s  <= {k1_s[0],  KEY[1]};
        sw9_s <= {sw9_s[0], SW[9]};
    end
    wire fault = sw9_s[1];

    reg [DB_BITS-1:0] db_cnt = 0;
    reg k0_stable = 1'b1, k0_prev = 1'b1;
    always @(posedge clk) begin
        if (k0_s[1] == k0_stable) db_cnt <= 0;
        else begin
            db_cnt <= db_cnt + 1'b1;
            if (&db_cnt) k0_stable <= k0_s[1];
        end
        k0_prev <= k0_stable;
    end
    wire start_pulse = k0_prev & ~k0_stable;      // falling edge = button pressed
    wire clear       = ~k1_s[1];

    // ---------------- golden data in on-chip ROM ----------------
    reg [47:0]      vrom [0:NV-1];   // {key_id, 5'b0, va_hi, expected}
    reg [8*W+7:0]   krom [0:NK-1];   // {offset, row7 .. row0}
    initial begin
        $readmemh("vectors/index_vectors.hex", vrom);
        $readmemh("vectors/keys.hex",          krom);
    end

    // ---------------- control FSM ----------------
    localparam S_IDLE = 2'd0, S_RUN = 2'd1, S_DRAIN = 2'd2, S_DONE = 2'd3;
    reg [1:0]    state = S_IDLE;
    reg [AW-1:0] addr  = 0;
    reg [2:0]    drain = 0;
    wire issue = (state == S_RUN);

    // pipeline: s0 address -> s1 vector word -> s2 key word -> s3 set index
    reg [47:0]    v1;            reg val1 = 0;
    reg [8*W+7:0] k2; reg [W-1:0] va2; reg [7:0] exp2; reg [7:0] kid2; reg val2 = 0;
    reg [7:0]     exp3, kid3;    reg val3 = 0;
    wire [7:0]    set_idx;

    always @(posedge clk) begin
        v1   <= vrom[addr];
        val1 <= issue;
        k2   <= krom[v1[43:40]];
        va2  <= v1[34:8];
        exp2 <= v1[7:0];
        kid2 <= v1[47:40];
        val2 <= val1;
        exp3 <= exp2;
        kid3 <= kid2;
        val3 <= val2;
    end

    // device under test: identical RTL to the one verified in T1
    wire [8*W-1:0] rows   = fault ? (k2[8*W-1:0] & ~{{(8*W-1){1'b0}}, 1'b1}) : k2[8*W-1:0];
    wire [7:0]     offset = k2[8*W+7:8*W];
    keyed_index #(.W(W)) dut (.clk(clk), .va_hi(va2), .rows(rows), .offset(offset), .set_idx(set_idx));

    // ---------------- result counters ----------------
    reg [15:0] errors = 0, checked = 0, sig = 0;
    reg [31:0] cycles = 0;
    reg [7:0]  first_bad = 8'hFF;

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE; addr <= 0; drain <= 0;
            errors <= 0; checked <= 0; sig <= 0; cycles <= 0; first_bad <= 8'hFF;
        end else begin
            case (state)
                S_IDLE, S_DONE: if (start_pulse) begin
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
                    if (drain == 3'd4) state <= S_DONE;   // let the last vectors leave the pipe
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

    // ---------------- display ----------------
    reg [15:0] shown;
    always @* case (SW[1:0])
        2'b00: shown = errors;
        2'b01: shown = checked;
        2'b10: shown = cycles[15:0];
        default: shown = sig;
    endcase

    hex7seg h0 (.x(shown[3:0]),     .seg(HEX0));
    hex7seg h1 (.x(shown[7:4]),     .seg(HEX1));
    hex7seg h2 (.x(shown[11:8]),    .seg(HEX2));
    hex7seg h3 (.x(shown[15:12]),   .seg(HEX3));
    hex7seg h4 (.x(first_bad[3:0]), .seg(HEX4));
    hex7seg h5 (.x(first_bad[7:4]), .seg(HEX5));

    reg [25:0] hb = 0;
    always @(posedge clk) hb <= hb + 1'b1;

    wire done = (state == S_DONE);
    assign LEDR[0]   = done & (errors == 0);
    assign LEDR[1]   = (state == S_RUN) | (state == S_DRAIN);
    assign LEDR[2]   = done;
    assign LEDR[6:3] = 4'b0000;
    assign LEDR[7]   = hb[25];
    assign LEDR[8]   = fault;
    assign LEDR[9]   = done & (errors != 0);
endmodule

// active-low 7-segment decoder, segment order {g,f,e,d,c,b,a}
module hex7seg (input wire [3:0] x, output reg [6:0] seg);
    always @* case (x)
        4'h0: seg = 7'b1000000; 4'h1: seg = 7'b1111001; 4'h2: seg = 7'b0100100; 4'h3: seg = 7'b0110000;
        4'h4: seg = 7'b0011001; 4'h5: seg = 7'b0010010; 4'h6: seg = 7'b0000010; 4'h7: seg = 7'b1111000;
        4'h8: seg = 7'b0000000; 4'h9: seg = 7'b0010000; 4'hA: seg = 7'b0001000; 4'hB: seg = 7'b0000011;
        4'hC: seg = 7'b1000110; 4'hD: seg = 7'b0100001; 4'hE: seg = 7'b0000110; default: seg = 7'b0001110;
    endcase
endmodule
