// top_p8.v - Phase 8: replay MGPUSim's real GEMM last-level-TLB stream on the board
//
// Closes the gap between the architectural model (ARCH: MGPUSim, 1024^3 GEMM x 8, live re-key v2) and the FPGA:
// MGPUSim exported every event that changes its L2 TLB (lookup hit, fill after a page walk,
// end of round, re-key + FlushPID) with its GPU cycle. The board replays those events through
// the same hardware as Phases 4-7 (keyed GF(2) index -> 256 x 8 region TLB -> real 4-level page
// walk in SDRAM), in GPU time (1 FPGA cycle = 20 GPU cycles, closed loop: each event waits its
// gap after the previous one finished), counts the victim fills of every set in every round
// (the k*_matrix.csv of MGPUSim), and scores every round with the Phase 7 live detector.
//
// Two modes (SW4):
//   SW4=0  what-if: the static (k off) MGPUSim stream; the BOARD re-keys the victim every k
//          active rounds (SW7:5) and flushes it - lookups that now miss become extra walks.
//          With k off it reproduces MGPUSim's static run exactly.
//   SW4=1  exact: the stream exported from MGPUSim's own run with that k (SW7:5). Re-keys happen
//          where the stream says; every hit must hit, every set must equal akita's set, every
//          flush count must equal akita's -> the board equals MGPUSim event for event.
//          (The 8 exact streams do not fit in one FPGA, so they are split over builds; a k that is
//          not in this build ends at once with LEDR9 on and 0 rounds.)
//
// Switches (latched at KEY0) cfg = SW9..SW4:
//   SW4   mode: 0 what-if, 1 exact
//   SW7:5 k: 000 off, 001 k1, 010 k2, 011 k4, 100 k8, 101 k16, 110 k32, 111 k64
//   SW8   attack: 0 benign GEMM only, 1 attacker footprint from round 31 (as Phase 7)
//   SW9   unused (keep 0)
//   SW3:0 value on HEX5..HEX0:
//     0 mismatches (exact checks + totals vs golden)  1 rounds        2 page walks (victim fills)
//     3 hits            4 re-keys          5 flushed entries     6 alarms      7 false alarms
//     8 first alarm     9 detection cycles A run cycles          B walk errors
//     C max detector cycles/round           D cycles spent in walks          E events   F signature
// KEY0 start   KEY1 clear
// LEDR0 PASS 1 running 2 done 3 alarm 4 re-key+flush 5 detecting 6 attack 7 heartbeat
//      8 stream A with re-key on  9 FAIL
// JTAG (ISSP "P8"): sources [0] remote [1] start [7:2] cfg [20:8] read address
//   read address bit 12 = 0: fill matrix word {round[11:5], 8-set group[4:0]} = 8 x 10-bit counts
//                         1: round record [6:0] = {flushed 12, epoch 7, alarm, walks 16, score 32}
`timescale 1ns/1ps
module top_p8 #(
    parameter NEV       = 65536,         // event ROM depth (all streams of this build)
    parameter NPG       = 2048,          // distinct 64 KB pages of the GEMM (page dictionary)
    parameter DB_BITS   = 19,
    parameter INIT_WAIT = 10000,
    parameter ATK_START = 31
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
    localparam AW = $clog2(NEV);

    // ---------------- clocks (as Phase 4b-7) ----------------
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

    // ---------------- inputs ----------------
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
    wire [20:0] src;
    reg  [20:0] src_s1 = 0, src_s2 = 0, src_s3 = 0;
    always @(posedge clk) begin src_s1 <= src; src_s2 <= src_s1; src_s3 <= src_s2; end
    wire       remote  = src_s2[0];
    wire       r_start = src_s2[1] & ~src_s3[1];
    wire [5:0] sel_cfg = remote ? src_s2[7:2] : sw_s2[9:4];
    wire [12:0] rd_addr = src_s2[20:8];
    wire start_pulse = ((k0_prev & ~k0_stable) | r_start) & locked;
    wire clear       = ~k1_s[1];

    // ---------------- ROMs ----------------
    (* ramstyle = "M10K" *) reg [39:0]    evrom [0:NEV-1];
    (* ramstyle = "M10K" *) reg [32:0]    pdict [0:NPG-1];      // {pid 2, VA[46:20], VA[19:16]}
    (* ramstyle = "M10K" *) reg [8*W+7:0] krom  [0:127];
    reg [39:0] strom [0:15];
    reg [95:0] gold  [0:63];
    initial begin
        $readmemh("rom/ev8.hex",   evrom);
        $readmemh("rom/pg8.hex",   pdict);
        $readmemh("rom/keys8.hex", krom);
        $readmemh("rom/st8.hex",   strom);
        $readmemh("rom/gold8.hex", gold);
    end

    // ---------------- SDRAM + walker ----------------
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
               S_ST0=5'd6, S_ST1=5'd7, S_FC=5'd8, S_FETCH=5'd9, S_FETCH2=5'd10, S_GAP=5'd11,
               S_DEC=5'd12, S_KEY=5'd13, S_IDX=5'd14, S_REQ=5'd15, S_WAIT=5'd16, S_WALK=5'd17,
               S_WALKW=5'd18, S_NEXT=5'd19, S_DET=5'd20, S_DETW=5'd21, S_RK=5'd22, S_FL=5'd23,
               S_FLW=5'd24, S_DONEC=5'd25, S_DONE=5'd26;
    reg [4:0]  state = S_IDLE;
    reg [5:0]  cfg   = 0;
    reg [AW-1:0] ptr = 0;
    reg [19:0] cnt = 0, len = 0;
    reg [6:0]  epoch = 0, rnd = 0;               // rnd = round being filled (0-based)
    reg        pt_ok = 1'b0, have = 1'b0, k_from_stream = 1'b0;
    reg [7:0]  active = 0;
    reg [19:0] gcnt = 0;
    reg [5:0]  fc = 0;
    wire       exact  = cfg[0];
    wire [3:0] c_str  = {exact, cfg[3:1]};
    wire [2:0] c_k    = exact ? 3'd0 : cfg[3:1];
    wire       c_atk  = cfg[4];
    wire [6:0] kmask = (c_k == 3'd1) ? 7'd0  : (c_k == 3'd2) ? 7'd1  : (c_k == 3'd3) ? 7'd3 :
                       (c_k == 3'd4) ? 7'd7  : (c_k == 3'd5) ? 7'd15 : (c_k == 3'd6) ? 7'd31 : 7'd63;
    wire [6:0] rnum   = rnd + 1'b1;
    wire       atk_now = c_atk && (rnum >= ATK_START);

    // event word (40 bits): [39:38] kind | [18:0] gap in FPGA cycles (GPU cycles / 20)
    //   H/F: [37:27] page index -> pdict, [26:19] akita set   R: [19] full   K: [25:19] epoch [37:26] flushed
    reg  [39:0] ew;    always @(posedge clk) ew <= evrom[ptr];
    reg  [32:0] pd;    always @(posedge clk) pd <= pdict[ew[37:27]];
    reg  [39:0] stw;   always @(posedge clk) stw <= strom[c_str];
    wire [1:0]  ekind = ew[39:38];
    wire [19:0] egap  = {1'b0, ew[18:0]};
    wire [1:0]  pid   = pd[32:31];
    wire [26:0] ereg  = pd[30:4];
    wire [3:0]  esub  = pd[3:0];
    wire [7:0]  eset  = ew[26:19];
    localparam K_H = 2'd0, K_F = 2'd1, K_R = 2'd2, K_K = 2'd3;

    wire [6:0]     kid = (pid == 2'd1) ? epoch : 7'd0;
    reg  [8*W+7:0] kw;   always @(posedge clk) kw <= krom[kid];
    wire [7:0] set_idx;
    keyed_index #(.W(W)) u_idx (.clk(clk), .va_hi(ereg), .rows(kw[8*W-1:0]),
                                .offset(kw[8*W+7:8*W]), .set_idx(set_idx));

    wire        t_busy, t_done, t_hit, t_sub, t_ev, t_cross;
    wire [11:0] t_flushed;
    tlb_region u_tlb (.clk(clk), .clr(state == S_CLR), .fault_lru(1'b0),
                      .flush(state == S_FL), .flush_pid(2'd1),
                      .req(state == S_REQ), .req_set(set_idx), .req_pid(pid),
                      .req_region(ereg), .req_sub(esub),
                      .busy(t_busy), .done(t_done), .hit(t_hit), .subfill(t_sub),
                      .evict_valid(t_ev), .evict_cross(t_cross), .flushed(t_flushed));

    wire w_busy, w_init_done, w_done, w_err;
    pt_walker #(.L0IDX(9'd0)) u_walk (.clk(clk), .init_start(state == S_PTI), .fault_leaf(1'b0),
                      .walk_start(state == S_WALK), .walk_pid(pid), .walk_vp({ereg, esub}),
                      .busy(w_busy), .init_done(w_init_done), .walk_done(w_done), .walk_err(w_err),
                      .m_ready(m_ready), .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_wdata(m_wdata),
                      .m_done(m_done), .m_rdata(m_rdata));

    // a walk is needed for every fill (F) and for every lookup that misses (H that now misses)
    wire need_walk = t_done && ((ekind == K_F) || !t_hit);
    wire victim    = (pid == 2'd1);

    // ---------------- detector view: 64 words x 4 sets x 4 bits (saturating) ----------------
    (* ramstyle = "M10K" *) reg [15:0] fram [0:63];
    wire [5:0]  d_addr;
    wire        in_det = (state == S_DET) || (state == S_DETW);
    wire [5:0]  f_raddr = in_det ? d_addr : set_idx[7:2];
    reg  [15:0] f_q;
    always @(posedge clk) f_q <= fram[f_raddr];
    wire [3:0]  f_old = f_q[4*set_idx[1:0] +: 4];
    wire [3:0]  f_new = (f_old == 4'hF) ? 4'hF : f_old + 1'b1;
    reg  [15:0] f_wd;
    always @* begin f_wd = f_q; f_wd[4*set_idx[1:0] +: 4] = f_new; end
    wire        f_we_inc = (state == S_WAIT) && need_walk && victim;
    always @(posedge clk) if (f_we_inc || state == S_FC) fram[(state == S_FC) ? fc : set_idx[7:2]] <= (state == S_FC) ? 16'd0 : f_wd;

    // ---------------- fill matrix: 128 rounds x 32 words x 8 sets x 10 bits ----------------
    (* ramstyle = "M10K" *) reg [79:0] mram [0:4095];
    wire        host_rd = (state == S_IDLE) || (state == S_DONE);
    wire [11:0] m_raddr = host_rd ? rd_addr[11:0] : {rnd, set_idx[7:3]};
    reg  [79:0] mq;
    always @(posedge clk) mq <= mram[m_raddr];
    wire [9:0]  m_old = mq[10*set_idx[2:0] +: 10];
    wire [9:0]  m_new = (m_old == 10'h3FF) ? 10'h3FF : m_old + 1'b1;
    reg  [79:0] m_wd;
    always @* begin m_wd = mq; m_wd[10*set_idx[2:0] +: 10] = m_new; end
    wire        m_clr = (state == S_FC) && (fc < 6'd32);
    always @(posedge clk) if (f_we_inc || m_clr) mram[m_clr ? {rnd, fc[4:0]} : {rnd, set_idx[7:3]}] <= m_clr ? 80'd0 : m_wd;

    // ---------------- round records ----------------
    (* ramstyle = "M10K" *) reg [55:0] rrec [0:127];       // {epoch 7, alarm, walks 16, score 32}
    reg [11:0] rfl [0:127];                                // flushed at the end of the round
    reg [55:0] rrec_q; reg [11:0] rfl_q;
    always @(posedge clk) begin rrec_q <= rrec[rd_addr[6:0]]; rfl_q <= rfl[rd_addr[6:0]]; end

    // ---------------- live detector (Phase 7) ----------------
    wire        d_done, d_alarm, d_busy;
    wire [31:0] d_score;
    wire [7:0]  d_N;
    wire [11:0] d_S;
    wire [6:0]  d_D;
    live_det u_det (.clk(clk), .rst_run(state == S_CLR), .go(state == S_DET),
                    .steer(1'b1), .atk(atk_now), .warm(1'b1), .hwin(1'b1),
                    .fr_addr(d_addr), .fr_data(f_q),
                    .done(d_done), .alarm(d_alarm), .score(d_score), .N(d_N), .Sk_o(d_S), .Dk_o(d_D), .busy(d_busy));

    reg [95:0] g_q; always @(posedge clk) g_q <= gold[cfg];

    // ---------------- counters ----------------
    reg [23:0] mism = 0, rounds = 0, walks = 0, hits = 0, rekeys = 0, flsum = 0, alarms = 0, falarms = 0,
               first = 0, react = 0, cycles = 0, werr = 0, dmax = 0, wcyc = 0, nev = 0;
    reg [31:0] sig = 0;
    reg [15:0] wrow = 0;
    reg [23:0] dcur = 0;
    reg        react_on = 1'b0, reacted = 1'b0, last_alarm = 1'b0, rfull = 1'b0;
    integer i;

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE;
            {mism, rounds, walks, hits, rekeys, flsum, alarms, falarms, first, react, cycles, werr, dmax, wcyc, nev} <= 0;
            sig <= 0;
        end else begin
            if (state >= S_FC && state <= S_FLW) cycles <= cycles + 1'b1;
            if (state == S_WALK || state == S_WALKW) wcyc <= wcyc + 1'b1;
            if (react_on && !reacted) react <= react + 1'b1;
            case (state)
                S_IDLE, S_DONE: if (start_pulse) begin
                    cfg <= sel_cfg; epoch <= 0; rnd <= 0; have <= 1'b0; active <= 0; fc <= 0;
                    {mism, rounds, walks, hits, rekeys, flsum, alarms, falarms, first, react, cycles, werr, dmax, wcyc, nev} <= 0;
                    sig <= 0; react_on <= 1'b0; reacted <= 1'b0; last_alarm <= 1'b0; wrow <= 0;
                    state <= S_CLR;
                end
                S_CLR:  state <= S_CLRW;
                S_CLRW: state <= S_CLRB;
                S_CLRB: if (!t_busy) state <= pt_ok ? S_ST0 : S_PTI;
                S_PTI:  state <= S_PTIW;
                S_PTIW: if (w_init_done) begin pt_ok <= 1'b1; state <= S_ST0; end
                S_ST0:  state <= S_ST1;                                   // stream table read
                S_ST1:  begin ptr <= stw[39:20]; len <= stw[19:0]; cnt <= 0; fc <= 0; state <= S_FC; end
                S_FC:   begin fc <= fc + 1'b1; if (fc == 6'd63) state <= S_FETCH; end   // clear this round's counts
                // ---- one event ----
                S_FETCH:  state <= (cnt == len) ? S_DONEC : S_FETCH2;
                S_FETCH2: begin gcnt <= egap; state <= S_GAP; end
                S_GAP:    if (gcnt == 0) state <= S_DEC; else gcnt <= gcnt - 1'b1;  // GPU time between events
                S_DEC: begin
                    nev <= nev + 1'b1;
                    case (ekind)
                        K_H, K_F: state <= S_KEY;
                        K_R: begin rfull <= ew[19]; state <= S_DET; end
                        default: begin                                   // K: re-key recorded by MGPUSim
                            if (exact) begin
                                epoch <= ew[25:19]; rekeys <= rekeys + 1'b1; state <= S_FL;
                            end else state <= S_NEXT;
                        end
                    endcase
                end
                S_KEY:  state <= S_IDX;
                S_IDX:  state <= S_REQ;
                S_REQ:  state <= S_WAIT;
                S_WAIT: if (t_done) begin
                    if (exact && (set_idx != eset || (ekind == K_H && !t_hit))) mism <= mism + 1'b1;
                    if (need_walk) begin
                        walks <= walks + 1'b1;
                        if (victim) begin wrow <= wrow + 1'b1; have <= 1'b1; end
                        state <= S_WALK;
                    end else begin
                        hits <= hits + 1'b1; state <= S_NEXT;
                    end
                end
                S_WALK:  state <= S_WALKW;
                S_WALKW: if (w_done) begin
                    if (w_err) werr <= werr + 1'b1;
                    state <= S_NEXT;
                end
                S_NEXT: begin ptr <= ptr + 1'b1; cnt <= cnt + 1'b1; state <= S_FETCH; end
                // ---- end of round: score it, then the fixed re-key timer (stream A) ----
                S_DET: begin
                    dcur <= 0; state <= S_DETW;
                    if (atk_now && rnum == ATK_START && !react_on) react_on <= 1'b1;
                end
                S_DETW: begin
                    dcur <= dcur + 1'b1;
                    if (d_done) begin
                        if (dcur + 1'b1 > dmax) dmax <= dcur + 1'b1;
                        rounds <= rounds + 1'b1;
                        sig <= {sig[30:0], sig[31]} ^ d_score;
                        last_alarm <= d_alarm;
                        rrec[rnd] <= {epoch, d_alarm, wrow, d_score};
                        rfl[rnd]  <= 12'd0;
                        if (d_alarm) begin
                            alarms <= alarms + 1'b1;
                            if (first == 0) first <= rnum;
                            if (!atk_now) falarms <= falarms + 1'b1;
                            if (react_on) reacted <= 1'b1;
                        end
                        state <= S_RK;
                    end
                end
                S_RK: begin
                    wrow <= 0;
                    if (!exact && rfull && have) begin
                        active <= active + 1'b1;
                        if (c_k != 3'd0 && (((active[6:0] + 1'b1) & kmask) == 0)) begin
                            epoch <= epoch + 1'b1; rekeys <= rekeys + 1'b1;
                            state <= S_FL;
                        end else begin rnd <= rnd + 1'b1; fc <= 0; ptr <= ptr + 1'b1; cnt <= cnt + 1'b1; state <= S_FC; end
                    end else begin rnd <= rnd + 1'b1; fc <= 0; ptr <= ptr + 1'b1; cnt <= cnt + 1'b1; state <= S_FC; end
                end
                S_FL:  state <= S_FLW;
                S_FLW: if (t_done) begin
                    flsum <= flsum + t_flushed;
                    if (exact) begin
                        if (t_flushed != ew[37:26]) mism <= mism + 1'b1;
                        rfl[rnd - 1'b1] <= t_flushed;                      // K follows the R of its round
                        state <= S_NEXT;
                    end else begin
                        rfl[rnd] <= t_flushed;
                        rnd <= rnd + 1'b1; fc <= 0; ptr <= ptr + 1'b1; cnt <= cnt + 1'b1; state <= S_FC;
                    end
                end
                // ---- end: totals vs golden ----
                S_DONEC: begin
                    if (g_q != {walks, flsum, rounds[7:0], sig}) mism <= mism + 1'b1;
                    state <= S_DONE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // ---------------- display ----------------
    reg [23:0] shown;
    always @* case (sw_s2[3:0])
        4'h0: shown = mism;    4'h1: shown = rounds;  4'h2: shown = walks;   4'h3: shown = hits;
        4'h4: shown = rekeys;  4'h5: shown = flsum;   4'h6: shown = alarms;  4'h7: shown = falarms;
        4'h8: shown = first;   4'h9: shown = react;   4'hA: shown = cycles;  4'hB: shown = werr;
        4'hC: shown = dmax;    4'hD: shown = wcyc;    4'hE: shown = nev;     default: shown = sig[23:0];
    endcase
    hex7seg h0 (.x(shown[3:0]),   .seg(HEX0));
    hex7seg h1 (.x(shown[7:4]),   .seg(HEX1));
    hex7seg h2 (.x(shown[11:8]),  .seg(HEX2));
    hex7seg h3 (.x(shown[15:12]), .seg(HEX3));
    hex7seg h4 (.x(shown[19:16]), .seg(HEX4));
    hex7seg h5 (.x(shown[23:20]), .seg(HEX5));

    wire done = (state == S_DONE);
    wire pass = done & (mism == 0) & (werr == 0) & (len != 0);
    reg  [7:0] run_count = 0;  reg was_done = 1'b0;
    always @(posedge clk) begin was_done <= done; if (done && !was_done) run_count <= run_count + 1'b1; end
    wire [79:0] rd_data = rd_addr[12] ? {12'd0, rfl_q, rrec_q} : mq;
    wire [488:0] probe = {rd_data, sig, cfg, done & ~pass, pass, done, run_count,
                          nev, wcyc, dmax, werr, cycles, react, first, falarms,
                          alarms, flsum, rekeys, hits, walks, rounds, mism};
`ifdef SIM
    reg [20:0] sim_src = 0;
    assign src = sim_src;
`else
    altsource_probe #(
        .sld_auto_instance_index("YES"), .sld_instance_index(0), .instance_id("P8"),
        .probe_width(489), .source_width(21), .source_initial_value("0"),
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
    assign LEDR[8] = ~exact & (c_k != 3'd0);
    assign LEDR[9] = (done & ~pass) | (done & (len == 0));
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
