// top_p7.v - Phase 7: prevention (fixed re-key every k rounds) and live detection on one chip
//
// Every round (1,024 accesses of the Phase 4 two-tenant trace, replayed 3 times = 96 rounds):
//   1. PREVENT: at the start of every k-th round the victim gets a new secret key and its TLB
//      entries are flushed (FlushPID), whether or not anyone attacks - so an attacker's eviction
//      sets go stale before they can be used (the PoC / Phase Two defence, as in Phase 4b);
//   2. the TLB (keyed index, 256 x 8 region TLB, real page walks in SDRAM) serves the accesses
//      and counts the fills (misses) of every set;
//   3. DETECT: at the end of the round the live detector (Phase 5 arithmetic, live_det.v) scores
//      all rounds so far and raises the alarm (LEDR3, counters). It does not change the re-key.
// Every round's miss count, score and alarm are compared on chip with the bit-exact model
// (tools/loopmodel.py, whose TLB part equals akita: tools/check_tlbmodel.py).
//
// Switches (latched at KEY0) = configuration number cfg = SW9..SW4:
//   SW6:4 re-key period k: 000 off, 001 k1, 010 k2, 011 k4, 100 k8, 101 k16, 110 k32, 111 k64
//   SW8:7 scenario: 00 benign only, 01 attack from round 1, 10 from round 41, 11 from round 81
//         (attack = attacker footprint T = 8 in every set, generated on chip as in Phase 5)
//   SW9   honeypot window: 0 mean of all rounds (PoC), 1 current round only
//   Layer C always uses the 60-round warm-up (the rule chosen after Phase 5):
//   it does not count before round 60.
//   SW3:0 value on HEX5..HEX0 (24-bit hex):
//     0 round mismatches vs model  1 rounds       2 alarms             3 re-keys
//     4 false alarms (no attack)   5 first alarm  6 detection cycles   7 misses (= page walks)
//     8 victim misses              9 run cycles   A flushed entries    B walk errors
//     C max detector cycles/round  D hits         E detector cycles    F signature (low 24 bits)
//   (6 = cycles from the end of the first attack round to the first alarm after it)
// KEY0 start   KEY1 clear
// LEDR0 PASS, 1 running, 2 done, 3 alarm (last round), 4 re-key + flush, 5 detecting,
//      6 attack active, 7 heartbeat, 8 re-keying on (k != off), 9 FAIL
`timescale 1ns/1ps
module top_p7 #(
    parameter NA        = 32768,         // trace length
    parameter NR        = 96,            // rounds = 3 passes over the trace
    parameter NE        = 32,
    parameter DB_BITS   = 19,
    parameter INIT_WAIT = 10000
) (
    input  wire        CLOCK_50,
    input  wire [3:0]  KEY,
    input  wire [9:0]  SW,
    output wire [9:0]  LEDR,
    output wire [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,
    output wire [12:0] DRAM_ADDR,
    output wire [1:0]  DRAM_BA,
    output wire        DRAM_CAS_N, DRAM_RAS_N, DRAM_WE_N, DRAM_CS_N, DRAM_CKE, DRAM_CLK,
    output wire        DRAM_LDQM, DRAM_UDQM,
    inout  wire [15:0] DRAM_DQ
);
    localparam W = 27;

    // ---------------- clocks (as Phase 4b) ----------------
    wire clk, clk_sd, locked;
`ifdef SIM
    assign clk = CLOCK_50;
    reg clk_sd_r = 1'b0;
    always @(CLOCK_50) clk_sd_r <= #17 CLOCK_50;
    assign clk_sd = clk_sd_r;
    assign locked = 1'b1;
`else
    altera_pll #(
        .fractional_vco_multiplier("false"),
        .reference_clock_frequency("50.0 MHz"),
        .operation_mode("normal"),
        .number_of_clocks(2),
        .output_clock_frequency0("50.000000 MHz"), .phase_shift0("0 ps"),     .duty_cycle0(50),
        .output_clock_frequency1("50.000000 MHz"), .phase_shift1("17000 ps"), .duty_cycle1(50),
        .pll_type("General"), .pll_subtype("General")
    ) u_pll (.rst(1'b0), .outclk({clk_sd, clk}), .locked(locked), .fboutclk(), .fbclk(1'b0), .refclk(CLOCK_50));
`endif
    assign DRAM_CLK = clk_sd;

    // ---------------- inputs: 2-flop synchronisers + debounce ----------------
    reg [1:0] k0_s = 2'b11, k1_s = 2'b11;
    reg [9:0] sw_s1 = 0, sw_s2 = 0;
    always @(posedge clk) begin k0_s <= {k0_s[0], KEY[0]}; k1_s <= {k1_s[0], KEY[1]}; sw_s1 <= SW; sw_s2 <= sw_s1; end
    reg [DB_BITS-1:0] db_cnt = 0;
    reg k0_stable = 1'b1, k0_prev = 1'b1;
    always @(posedge clk) begin
        if (k0_s[1] == k0_stable) db_cnt <= 0;
        else begin db_cnt <= db_cnt + 1'b1; if (&db_cnt) k0_stable <= k0_s[1]; end
        k0_prev <= k0_stable;
    end
    // JTAG sources: [0] remote [1] start [7:2] cfg
    wire [7:0] src;
    reg  [7:0] src_s1 = 0, src_s2 = 0, src_s3 = 0;
    always @(posedge clk) begin src_s1 <= src; src_s2 <= src_s1; src_s3 <= src_s2; end
    wire       remote  = src_s2[0];
    wire       r_start = src_s2[1] & ~src_s3[1];
    wire [5:0] sel_cfg = remote ? src_s2[7:2] : sw_s2[9:4];
    wire start_pulse = ((k0_prev & ~k0_stable) | r_start) & locked;
    wire clear       = ~k1_s[1];

    // ---------------- ROMs ----------------
    (* ramstyle = "M10K" *) reg [49:0]    trom [0:NA-1];
    reg [8*W+7:0] krom [0:NE-1];
    (* ramstyle = "M10K" *) reg [42:0]    gold [0:64*NR-1];   // {misses 11, alarm, score 31} per cfg and round
    initial begin
        $readmemh("vectors/rekey_trace50.hex", trom);
        $readmemh("vectors/epoch_keys.hex",    krom);
        $readmemh("rom/gold7.hex",             gold);
    end

    // ---------------- SDRAM + walker (Phase 4b) ----------------
    wire        m_ready, m_req, m_we, m_done, sd_init_done;
    wire [24:0] m_addr;
    wire [31:0] m_wdata, m_rdata;
    wire [23:0] sd_refreshes;
    sdram_ctrl #(.INIT_WAIT(INIT_WAIT)) u_sd (
        .clk(clk), .sample_late(1'b0),
        .req(m_req), .we(m_we), .addr(m_addr), .wdata(m_wdata),
        .ready(m_ready), .done(m_done), .rdata(m_rdata), .init_done(sd_init_done), .refreshes(sd_refreshes),
        .sd_a(DRAM_ADDR), .sd_ba(DRAM_BA), .sd_cs_n(DRAM_CS_N), .sd_ras_n(DRAM_RAS_N),
        .sd_cas_n(DRAM_CAS_N), .sd_we_n(DRAM_WE_N), .sd_cke(DRAM_CKE), .sd_dqm({DRAM_UDQM, DRAM_LDQM}),
        .sd_dq(DRAM_DQ));

    // ---------------- control ----------------
    localparam S_IDLE=5'd0, S_CLR=5'd1, S_CLRW=5'd2, S_CLRB=5'd3, S_PTI=5'd4, S_PTIW=5'd5,
               S_RB=5'd6, S_FL=5'd7, S_FLW=5'd8, S_FC=5'd9, S_FETCH=5'd10, S_KEY=5'd11, S_IDX=5'd12,
               S_REQ=5'd13, S_WAIT=5'd14, S_WALK=5'd15, S_WALKW=5'd16, S_DET=5'd17, S_DETW=5'd18,
               S_DONE=5'd19;
    reg [4:0]  state = S_IDLE;
    reg [16:0] addr  = 0;                        // 3 x 32,768 accesses
    reg [6:0]  r     = 0;                        // round being processed (0-based)
    reg [5:0]  cfg   = 0;
    reg [4:0]  kidx  = 0;                        // key of the victim: epochs reuse keys 1..31 after 31
    reg [6:0]  epoch = 0;
    reg        pt_ok = 1'b0;
    wire [2:0] c_k    = cfg[2:0];
    wire [1:0] c_scen = cfg[4:3];
    wire       c_hwin = cfg[5];                  // 1 = honeypot over the current round
    wire       c_warm = 1'b1, c_raw = 1'b0;      // 60-round warm-up always; steered view
    // k = 2^(code-1); re-key when (r mod k) == 0
    wire [6:0] kmask = (c_k == 3'd1) ? 7'd0  : (c_k == 3'd2) ? 7'd1  : (c_k == 3'd3) ? 7'd3 :
                       (c_k == 3'd4) ? 7'd7  : (c_k == 3'd5) ? 7'd15 : (c_k == 3'd6) ? 7'd31 : 7'd63;
    wire       rekey_due = (c_k != 3'd0) && (r != 0) && ((r & kmask) == 0);
    wire [6:0] atk_start = (c_scen == 2'd1) ? 7'd1 : (c_scen == 2'd2) ? 7'd41 : (c_scen == 2'd3) ? 7'd81 : 7'd127;
    wire [6:0] rnum  = r + 1'b1;                 // 1-based round number
    wire       atk_now = (c_scen != 2'd0) && (rnum >= atk_start);

    reg  [49:0]    tw;   always @(posedge clk) tw <= trom[addr[14:0]];
    wire [1:0]     pid = tw[49] ? 2'd2 : 2'd1;
    wire [4:0]     kid = (pid == 2'd1) ? kidx : 5'd0;
    reg  [8*W+7:0] kw;   always @(posedge clk) kw <= krom[kid];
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

    wire w_busy, w_init_done, w_done, w_err;
    pt_walker u_walk (.clk(clk), .init_start(state == S_PTI), .fault_leaf(1'b0),
                      .walk_start(state == S_WALK), .walk_pid(pid), .walk_vp(tw[30:0]),
                      .busy(w_busy), .init_done(w_init_done), .walk_done(w_done), .walk_err(w_err),
                      .m_ready(m_ready), .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_wdata(m_wdata),
                      .m_done(m_done), .m_rdata(m_rdata));

    // ---------------- per-round fill counts: 64 words x 4 sets x 4 bits ----------------
    (* ramstyle = "M10K" *) reg [15:0] fram [0:63];
    wire [5:0]  d_addr;
    reg  [5:0]  fc = 0;
    wire        in_det = (state == S_DET) || (state == S_DETW);
    wire [5:0]  f_raddr = in_det ? d_addr : set_idx[7:2];
    reg  [15:0] f_q;
    always @(posedge clk) f_q <= fram[f_raddr];
    wire [3:0]  f_old = f_q[4*set_idx[1:0] +: 4];
    wire [3:0]  f_new = (f_old == 4'hF) ? 4'hF : f_old + 1'b1;
    reg  [15:0] f_wd;
    always @* begin f_wd = f_q; f_wd[4*set_idx[1:0] +: 4] = f_new; end
    wire        f_we_inc = (state == S_WAIT) && t_done && !t_hit;
    wire        f_we     = f_we_inc || (state == S_FC);
    wire [5:0]  f_waddr  = (state == S_FC) ? fc : set_idx[7:2];
    always @(posedge clk) if (f_we) fram[f_waddr] <= (state == S_FC) ? 16'd0 : f_wd;

    // ---------------- live detector ----------------
    wire        d_done, d_alarm, d_busy;
    wire [31:0] d_score;
    wire [7:0]  d_N;
    wire [11:0] d_S;
    wire [6:0]  d_D;
    live_det u_det (.clk(clk), .rst_run(state == S_CLR), .go(state == S_DET),
                    .steer(~c_raw), .atk(atk_now), .warm(c_warm), .hwin(c_hwin),
                    .fr_addr(d_addr), .fr_data(f_q),
                    .done(d_done), .alarm(d_alarm), .score(d_score), .N(d_N), .Sk_o(d_S), .Dk_o(d_D), .busy(d_busy));

    // golden for this configuration and round
    wire [12:0] g_addr = {cfg, 7'd0} - {cfg, 5'd0} + r;     // cfg*96 + r
    reg  [42:0] g_q;
    always @(posedge clk) g_q <= gold[g_addr];

    // ---------------- counters ----------------
    reg [23:0] mism = 0, rounds = 0, alarms = 0, rekeys = 0, frekeys = 0, first = 0, react = 0,
               misses = 0, missv = 0, cycles = 0, flsum = 0, werr = 0, dmax = 0, hits = 0, dcyc = 0;
    reg [31:0] sig = 0;
    reg [10:0] rmiss = 0;   // misses in this round (<= 1024)
    reg [23:0] dcur = 0;
    reg        react_on = 1'b0, reacted = 1'b0, last_alarm = 1'b0;

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE;
            {mism, rounds, alarms, rekeys, frekeys, first, react, misses, missv, cycles, flsum, werr, dmax, hits, dcyc} <= 0;
            sig <= 0;
        end else begin
            if (state >= S_RB && state <= S_DETW) cycles <= cycles + 1'b1;
            if (in_det) dcyc <= dcyc + 1'b1;
            if (react_on && !reacted) react <= react + 1'b1;
            case (state)
                S_IDLE, S_DONE: if (start_pulse) begin
                    cfg <= sel_cfg; addr <= 0; r <= 0; epoch <= 0; kidx <= 0;
                    {mism, rounds, alarms, rekeys, frekeys, first, react, misses, missv, cycles, flsum, werr, dmax, hits, dcyc} <= 0;
                    sig <= 0; react_on <= 1'b0; reacted <= 1'b0; last_alarm <= 1'b0;
                    state <= S_CLR;
                end
                S_CLR:  state <= S_CLRW;
                S_CLRW: state <= S_CLRB;
                S_CLRB: if (!t_busy) state <= pt_ok ? S_RB : S_PTI;
                S_PTI:  state <= S_PTIW;
                S_PTIW: if (w_init_done) begin pt_ok <= 1'b1; state <= S_RB; end
                // ---- round begin: PREVENT - re-key + flush every k rounds (fixed timer) ----
                S_RB: begin
                    rmiss <= 0; fc <= 0;
                    if (rekey_due) begin
                        epoch <= epoch + 1'b1; kidx <= (kidx == 5'd31) ? 5'd1 : kidx + 1'b1;
                        rekeys <= rekeys + 1'b1;
                        state <= S_FL;
                    end else state <= S_FC;
                end
                S_FL:   state <= S_FLW;
                S_FLW:  if (t_done) begin
                    flsum <= flsum + t_flushed;
                    state <= S_FC;
                end
                S_FC:   begin fc <= fc + 1'b1; if (fc == 6'd63) state <= S_FETCH; end   // clear fill counts
                // ---- one access (as Phase 4b) ----
                S_FETCH: state <= S_KEY;
                S_KEY:   state <= S_IDX;
                S_IDX:   state <= S_REQ;
                S_REQ:   state <= S_WAIT;
                S_WAIT:  if (t_done) begin
                    if (t_hit) begin
                        hits <= hits + 1'b1;
                        if (addr[9:0] == 10'd1023) state <= S_DET; else begin addr <= addr + 1'b1; state <= S_FETCH; end
                    end else begin
                        misses <= misses + 1'b1; rmiss <= rmiss + 1'b1;
                        if (pid == 2'd1) missv <= missv + 1'b1;
                        state <= S_WALK;
                    end
                end
                S_WALK:  state <= S_WALKW;
                S_WALKW: if (w_done) begin
                    if (w_err) werr <= werr + 1'b1;
                    if (addr[9:0] == 10'd1023) state <= S_DET; else begin addr <= addr + 1'b1; state <= S_FETCH; end
                end
                // ---- end of round: score it ----
                S_DET: begin
                    dcur <= 0; state <= S_DETW;
                    if (atk_now && rnum == atk_start && !react_on) react_on <= 1'b1;   // detection clock starts at the end of the first attack round
                end
                S_DETW: begin
                    dcur <= dcur + 1'b1;
                    if (d_done) begin
                        if (dcur + 1'b1 > dmax) dmax <= dcur + 1'b1;
                        rounds <= rounds + 1'b1;
                        if (d_score[30:0] != g_q[30:0] || d_score[31] || d_alarm != g_q[31] || rmiss != g_q[42:32]) mism <= mism + 1'b1;
                        sig <= {sig[30:0], sig[31]} ^ d_score;
                        last_alarm <= d_alarm;
                        if (d_alarm) begin
                            alarms <= alarms + 1'b1;
                            if (first == 0) first <= rnum;
                            if (!atk_now) frekeys <= frekeys + 1'b1;        // false alarm (no attack this round)
                            if (react_on) reacted <= 1'b1;                  // attack detected: stop the clock
                        end
                        addr <= addr + 1'b1;
                        if (r == NR - 1) state <= S_DONE; else begin r <= r + 1'b1; state <= S_RB; end
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // ---------------- display ----------------
    reg [23:0] shown;
    always @* case (sw_s2[3:0])
        4'h0: shown = mism;    4'h1: shown = rounds;  4'h2: shown = alarms;  4'h3: shown = rekeys;
        4'h4: shown = frekeys; 4'h5: shown = first;   4'h6: shown = react;   4'h7: shown = misses;
        4'h8: shown = missv;   4'h9: shown = cycles;  4'hA: shown = flsum;   4'hB: shown = werr;
        4'hC: shown = dmax;    4'hD: shown = hits;    4'hE: shown = dcyc;    default: shown = sig[23:0];
    endcase
    hex7seg h0 (.x(shown[3:0]),   .seg(HEX0));
    hex7seg h1 (.x(shown[7:4]),   .seg(HEX1));
    hex7seg h2 (.x(shown[11:8]),  .seg(HEX2));
    hex7seg h3 (.x(shown[15:12]), .seg(HEX3));
    hex7seg h4 (.x(shown[19:16]), .seg(HEX4));
    hex7seg h5 (.x(shown[23:20]), .seg(HEX5));

    wire done = (state == S_DONE);
    wire pass = done & (mism == 0) & (werr == 0) & (rounds == NR);
    reg  [7:0] run_count = 0;  reg was_done = 1'b0;
    always @(posedge clk) begin was_done <= done; if (done && !was_done) run_count <= run_count + 1'b1; end
    wire [432:0] probe = {sig, cfg, done & ~pass, pass, done, run_count,
                          sig[23:0], dcyc, hits, dmax, werr, flsum, cycles, missv,
                          misses, react, first, frekeys, rekeys, alarms, rounds, mism};
`ifdef SIM
    assign src = 8'd0;
`else
    altsource_probe #(
        .sld_auto_instance_index("YES"), .sld_instance_index(0), .instance_id("P7"),
        .probe_width(433), .source_width(8), .source_initial_value("0"),
        .enable_metastability("NO")
    ) u_issp (.probe(probe), .source(src));
`endif

    reg [25:0] hb = 0;
    always @(posedge clk) hb <= hb + 1'b1;
    assign LEDR[0] = pass;
    assign LEDR[1] = ~done & (state != S_IDLE);
    assign LEDR[2] = done;
    assign LEDR[3] = last_alarm;
    assign LEDR[4] = (state == S_FL) | (state == S_FLW);
    assign LEDR[5] = in_det;
    assign LEDR[6] = atk_now & (state != S_IDLE);
    assign LEDR[7] = hb[25];
    assign LEDR[8] = (c_k != 3'd0);
    assign LEDR[9] = done & ~pass;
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
