// top_p4.v - Phase 4 / Test T5: live re-key + FlushPID on the DE1-SoC
//
// Same 32,768-access benign trace as Phase 3. PID 1 is the protected tenant
// (victim), PID 2 stays on the published map. One round = one 1,024-access time
// slice. Every k rounds the hardware hypervisor step runs, exactly like
// samples/liverekey in the simulator:
//     epoch++ ; victim key <- epoch key (secret matrix + offset) ; FlushPID(victim)
// Every access outcome is compared with akita's for the selected k.
//
// Controls (switches sampled when KEY0 is pressed)
//   KEY0  start (clears the TLB first)      KEY1  clear results
//   SW6:4 rotation period: 0 off, 1 k=1, 2 k=2, 3 k=4, 4 k=8, 5 k=16 (6,7 = off)
//   SW9   fault: re-key WITHOUT flush (stale victim entries stay in the TLB)
//   SW3:0 value shown on HEX5..HEX0 (24-bit hex):
//         0 mismatches   1 hits   2 misses   3 victim misses (page walks)   4 other misses
//         5 valid evictions   6 cross-tenant evictions   7 flushed entries   8 re-keys
//         9 total cycles   A flush cycles   B accesses checked   C current epoch
// LEDs: LEDR0 PASS, LEDR1 running, LEDR2 done, LEDR3 flushing, LEDR6 fault on,
//       LEDR7 heartbeat, LEDR9 FAIL
`timescale 1ns/1ps
module top_p4 #(
    parameter NA      = 32768,     // accesses in vectors/rekey_trace.hex
    parameter NE      = 32,        // epoch keys in vectors/epoch_keys.hex
    parameter SLICE_B = 10,        // one round = 2^10 = 1,024 accesses
    parameter DB_BITS = 19         // debounce, 10.5 ms at 50 MHz
) (
    input  wire       CLOCK_50,
    input  wire [3:0] KEY,
    input  wire [9:0] SW,
    output wire [9:0] LEDR,
    output wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5
);
    localparam W = 27, AW = 15;
    wire clk = CLOCK_50;

    // ---------------- buttons ----------------
    reg [1:0] k0_s = 2'b11, k1_s = 2'b11;
    always @(posedge clk) begin k0_s <= {k0_s[0], KEY[0]}; k1_s <= {k1_s[0], KEY[1]}; end
    reg [DB_BITS-1:0] db_cnt = 0;
    reg k0_stable = 1'b1, k0_prev = 1'b1;
    always @(posedge clk) begin
        if (k0_s[1] == k0_stable) db_cnt <= 0;
        else begin db_cnt <= db_cnt + 1'b1; if (&db_cnt) k0_stable <= k0_s[1]; end
        k0_prev <= k0_stable;
    end
    wire start_pulse = k0_prev & ~k0_stable;
    wire clear       = ~k1_s[1];

    // ---------------- golden data ----------------
    reg [63:0]    trom [0:NA-1];   // {pid, 6 x outcome nibble, 0, VA[46:16]}
    reg [8*W+7:0] krom [0:NE-1];   // epoch keys {offset, row7..row0}; epoch 0 = published
    initial begin
        $readmemh("vectors/rekey_trace.hex", trom);
        $readmemh("vectors/epoch_keys.hex",  krom);
    end

    // ---------------- control ----------------
    localparam S_IDLE = 4'd0, S_CLR = 4'd1, S_CLRW = 4'd2, S_CLRB = 4'd3, S_CHK = 4'd4,
               S_FL = 4'd5, S_FLW = 4'd6, S_FETCH = 4'd7, S_KEY = 4'd8, S_IDX = 4'd9,
               S_REQ = 4'd10, S_WAIT = 4'd11, S_DONE = 4'd12;
    reg [3:0]    state = S_IDLE;
    reg [AW-1:0] addr  = 0;
    reg [2:0]    mode  = 3'd0;     // index into {off, 1, 2, 4, 8, 16}
    reg [4:0]    kmask = 5'd0;     // k-1 (k is a power of two)
    reg          rot   = 1'b0;     // rotation enabled
    reg          fault = 1'b0;
    reg [4:0]    epoch = 0;

    reg  [63:0]    tw;   always @(posedge clk) tw <= trom[addr];
    wire [1:0]     pid   = tw[63:62];
    wire [4:0]     kid   = (pid == 2'd1) ? epoch : 5'd0;      // victim uses the epoch key
    reg  [8*W+7:0] kw;   always @(posedge clk) kw <= krom[kid];
    wire [3:0]     exp_out = tw[61 - 4*mode -: 4];            // {hit, subfill, evict, cross}

    wire [7:0] set_idx;
    keyed_index #(.W(W)) u_idx (.clk(clk), .va_hi(tw[30:4]), .rows(kw[8*W-1:0]),
                                .offset(kw[8*W+7:8*W]), .set_idx(set_idx));

    wire        t_busy, t_done, t_hit, t_sub, t_ev, t_cross;
    wire [11:0] t_flushed;
    tlb_region u_tlb (.clk(clk), .clr(state == S_CLR), .fault_lru(1'b0),
                      .flush(state == S_FL), .flush_pid(2'd1),
                      .req(state == S_REQ), .req_set(set_idx), .req_pid(pid),
                      .req_region(tw[30:4]), .req_sub(tw[3:0]),
                      .busy(t_busy), .done(t_done), .hit(t_hit), .subfill(t_sub),
                      .evict_valid(t_ev), .evict_cross(t_cross), .flushed(t_flushed));
    wire [3:0] got = {t_hit, t_sub, t_ev, t_cross};

    // re-key due before access addr: start of a round, round number a multiple of k
    wire [AW-SLICE_B-1:0] round = addr[AW-1:SLICE_B];
    wire rekey_due = rot && addr != 0 && addr[SLICE_B-1:0] == 0 && (round[4:0] & kmask) == 0;

    // ---------------- counters ----------------
    reg [23:0] mism = 0, hits = 0, misses = 0, missv = 0, misso = 0, evs = 0, xevs = 0,
               flsum = 0, rekeys = 0, cycles = 0, flcyc = 0, checked = 0;

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE; epoch <= 0;
            {mism, hits, misses, missv, misso, evs, xevs, flsum, rekeys, cycles, flcyc, checked} <= 0;
        end else begin
            if (state != S_IDLE && state != S_DONE) cycles <= cycles + 1'b1;
            if (state == S_FL || state == S_FLW)    flcyc  <= flcyc + 1'b1;
            case (state)
                S_IDLE, S_DONE: if (start_pulse) begin
                    case (SW[6:4])
                        3'd1: begin mode <= 3'd1; kmask <= 5'd0;  rot <= 1'b1; end
                        3'd2: begin mode <= 3'd2; kmask <= 5'd1;  rot <= 1'b1; end
                        3'd3: begin mode <= 3'd3; kmask <= 5'd3;  rot <= 1'b1; end
                        3'd4: begin mode <= 3'd4; kmask <= 5'd7;  rot <= 1'b1; end
                        3'd5: begin mode <= 3'd5; kmask <= 5'd15; rot <= 1'b1; end
                        default: begin mode <= 3'd0; kmask <= 5'd0; rot <= 1'b0; end
                    endcase
                    fault <= SW[9]; addr <= 0; epoch <= 0;
                    {mism, hits, misses, missv, misso, evs, xevs, flsum, rekeys, cycles, flcyc, checked} <= 0;
                    state <= S_CLR;
                end
                S_CLR:   state <= S_CLRW;
                S_CLRW:  state <= S_CLRB;
                S_CLRB:  if (!t_busy) state <= S_CHK;
                S_CHK:   if (rekey_due) begin                    // hypervisor step
                             epoch  <= epoch + 1'b1;             // new secret key for the victim
                             rekeys <= rekeys + 1'b1;
                             state  <= fault ? S_FETCH : S_FL;   // fault: skip the flush
                         end else state <= S_FETCH;
                S_FL:    state <= S_FLW;                         // FlushPID(victim) pulse
                S_FLW:   if (t_done) begin flsum <= flsum + t_flushed; state <= S_FETCH; end
                S_FETCH: state <= S_KEY;
                S_KEY:   state <= S_IDX;
                S_IDX:   state <= S_REQ;
                S_REQ:   state <= S_WAIT;
                S_WAIT:  if (t_done) begin
                    checked <= checked + 1'b1;
                    if (got != exp_out) mism <= mism + 1'b1;
                    if (t_hit) hits <= hits + 1'b1;
                    else begin
                        misses <= misses + 1'b1;
                        if (pid == 2'd1) missv <= missv + 1'b1; else misso <= misso + 1'b1;
                    end
                    if (t_ev)    evs  <= evs + 1'b1;
                    if (t_cross) xevs <= xevs + 1'b1;
                    if (addr == NA-1) state <= S_DONE;
                    else begin addr <= addr + 1'b1; state <= S_CHK; end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // ---------------- display ----------------
    reg [23:0] shown;
    always @* case (SW[3:0])
        4'h0: shown = mism;   4'h1: shown = hits;   4'h2: shown = misses; 4'h3: shown = missv;
        4'h4: shown = misso;  4'h5: shown = evs;    4'h6: shown = xevs;   4'h7: shown = flsum;
        4'h8: shown = rekeys; 4'h9: shown = cycles; 4'hA: shown = flcyc;  4'hB: shown = checked;
        4'hC: shown = {19'd0, epoch};
        default: shown = 24'd0;
    endcase
    hex7seg h0 (.x(shown[3:0]),   .seg(HEX0));
    hex7seg h1 (.x(shown[7:4]),   .seg(HEX1));
    hex7seg h2 (.x(shown[11:8]),  .seg(HEX2));
    hex7seg h3 (.x(shown[15:12]), .seg(HEX3));
    hex7seg h4 (.x(shown[19:16]), .seg(HEX4));
    hex7seg h5 (.x(shown[23:20]), .seg(HEX5));

    reg [25:0] hb = 0;
    always @(posedge clk) hb <= hb + 1'b1;
    wire done = (state == S_DONE);
    assign LEDR[0]   = done & (mism == 0);
    assign LEDR[1]   = ~done & (state != S_IDLE);
    assign LEDR[2]   = done;
    assign LEDR[3]   = (state == S_FL) | (state == S_FLW);
    assign LEDR[5:4] = 2'b00;
    assign LEDR[6]   = fault;
    assign LEDR[7]   = hb[25];
    assign LEDR[8]   = rot;
    assign LEDR[9]   = done & (mism != 0);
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
