// top_p3.v - Phase 3 / Test T4: full TLB on the DE1-SoC, replaying akita's trace
//
// 32,768 accesses from two time-sliced benign tenants (GEMM-like PID 1,
// graph-like PID 2) are stored in on-chip ROM together with the outcome akita's
// region TLB produced for each one. Press KEY0: every access goes
//   trace ROM -> keyed_index (set) -> tlb_region (hit / sub-fill / evict)
// and the hardware outcome is compared with akita's, access by access.
//
// Controls (switches are sampled when KEY0 is pressed)
//   KEY0  start a run (clears the TLB first)      KEY1  clear results
//   SW8   0 = published map for both tenants, 1 = secret key per tenant
//   SW9   fault injection: LRU replaced by "always evict way 0"
//   SW2:0 value shown on HEX5..HEX0 (24-bit hex):
//         0 mismatches  1 hits  2 misses  3 sub-fills
//         4 valid evictions  5 cross-tenant evictions  6 cycles  7 accesses checked
// LEDs: LEDR0 PASS, LEDR1 running, LEDR2 done, LEDR6 fault on, LEDR7 heartbeat,
//       LEDR8 keyed mode, LEDR9 FAIL
`timescale 1ns/1ps
module top_p3 #(
    parameter NA      = 32768,     // accesses in vectors/trace.hex
    parameter NK      = 16,        // keys in vectors/keys.hex
    parameter KEY_P1  = 3,         // key id used by tenant 1 in keyed mode
    parameter KEY_P2  = 7,         // key id used by tenant 2 in keyed mode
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

    // ---------------- buttons / switches ----------------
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
    reg [47:0]    trom [0:NA-1];   // {pid, pub outcome, keyed outcome, 0, VA[46:16]}
    reg [8*W+7:0] krom [0:NK-1];   // {offset, row7..row0}
    initial begin
        $readmemh("vectors/trace.hex", trom);
        $readmemh("vectors/keys.hex",  krom);
    end

    // ---------------- control ----------------
    localparam S_IDLE = 4'd0, S_CLR = 4'd1, S_CLRW = 4'd2, S_CLRB = 4'd3, S_FETCH = 4'd4,
               S_KEY = 4'd5, S_IDX = 4'd6, S_REQ = 4'd7, S_WAIT = 4'd8, S_DONE = 4'd9;
    reg [3:0]    state = S_IDLE;
    reg [AW-1:0] addr  = 0;
    reg          mode  = 1'b0, fault = 1'b0;     // latched at start

    reg  [47:0]    tw;   always @(posedge clk) tw <= trom[addr];
    wire [1:0]     pid    = tw[47:46];
    wire [3:0]     kid    = !mode ? 4'd0 : (pid == 2'd1 ? KEY_P1[3:0] : KEY_P2[3:0]);
    reg  [8*W+7:0] kw;   always @(posedge clk) kw <= krom[kid];
    wire [3:0]     exp_out = mode ? tw[41:38] : tw[45:42];   // {hit, subfill, evict, cross-tenant}

    wire [7:0] set_idx;
    keyed_index #(.W(W)) u_idx (.clk(clk), .va_hi(tw[30:4]), .rows(kw[8*W-1:0]),
                                .offset(kw[8*W+7:8*W]), .set_idx(set_idx));

    wire t_busy, t_done, t_hit, t_sub, t_ev, t_cross;
    tlb_region u_tlb (.clk(clk), .clr(state == S_CLR), .fault_lru(fault),
                      .req(state == S_REQ), .req_set(set_idx), .req_pid(pid),
                      .req_region(tw[30:4]), .req_sub(tw[3:0]),
                      .busy(t_busy), .done(t_done), .hit(t_hit), .subfill(t_sub),
                      .evict_valid(t_ev), .evict_cross(t_cross));
    wire [3:0] got = {t_hit, t_sub, t_ev, t_cross};

    // ---------------- counters ----------------
    reg [23:0] mism = 0, hits = 0, misses = 0, subs = 0, evs = 0, xevs = 0, cycles = 0, checked = 0;

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE;
            {mism, hits, misses, subs, evs, xevs, cycles, checked} <= 0;
        end else begin
            if (state != S_IDLE && state != S_DONE) cycles <= cycles + 1'b1;
            case (state)
                S_IDLE, S_DONE: if (start_pulse) begin
                    mode <= SW[8]; fault <= SW[9]; addr <= 0;
                    {mism, hits, misses, subs, evs, xevs, cycles, checked} <= 0;
                    state <= S_CLR;
                end
                S_CLR:   state <= S_CLRW;                    // clr pulse to the TLB
                S_CLRW:  state <= S_CLRB;                    // let busy rise
                S_CLRB:  if (!t_busy) state <= S_FETCH;      // 256 sets cleared
                S_FETCH: state <= S_KEY;                     // trace word read
                S_KEY:   state <= S_IDX;                     // key word read
                S_IDX:   state <= S_REQ;                     // set index registered
                S_REQ:   state <= S_WAIT;                    // access issued
                S_WAIT:  if (t_done) begin
                    checked <= checked + 1'b1;
                    if (got != exp_out) mism <= mism + 1'b1;
                    if (t_hit) hits <= hits + 1'b1; else misses <= misses + 1'b1;
                    if (t_sub)   subs  <= subs + 1'b1;
                    if (t_ev)    evs   <= evs + 1'b1;
                    if (t_cross) xevs <= xevs + 1'b1;
                    if (addr == NA-1) state <= S_DONE;
                    else begin addr <= addr + 1'b1; state <= S_FETCH; end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // ---------------- display ----------------
    reg [23:0] shown;
    always @* case (SW[2:0])
        3'd0: shown = mism;    3'd1: shown = hits;  3'd2: shown = misses; 3'd3: shown = subs;
        3'd4: shown = evs;     3'd5: shown = xevs; 3'd6: shown = cycles; default: shown = checked;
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
    assign LEDR[5:3] = 3'b000;
    assign LEDR[6]   = fault;
    assign LEDR[7]   = hb[25];
    assign LEDR[8]   = mode;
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
