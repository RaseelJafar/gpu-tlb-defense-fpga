// top_p11.v - Phase 11: the full defence on one chip (re-key every k rounds, live detection, decoy on alarm)
//
// Built on Phase 9a (MGPUSim's GEMM victim replayed event by event on the keyed 256 x 8 TLB with real page
// walks in SDRAM; the liverekeyprobe attacker as a second tenant). New in Phase 11:
//   * the detector runs on TWO channels from real on-chip counters, one per tenant (live_det2.v):
//       ch 0 = the victim's per-set fills (steered), ch 1 = the other tenant's per-set TLB accesses
//     (counted from its actual prime and probe operations; no synthetic footprint); alarm = ch0 | ch1
//   * PREVENT (always on; a tenant must not be able to trigger re-keying): the victim's key is changed every k rounds
//     by a fixed round count, never by the alarm. k code (SW7:5): 0 static, 1 k1, 4 k8, 5 k16, 6 k32, 7 k64.
//     Exact MGPUSim streams re-key at their recorded K events; the 9a attack stream re-keys on the board's
//     own timer (static, k64, k32, k1 - the attacker evicts the victim every round, so these coincide).
//   * DECEIVE (reactive): an alarm arms the decoy (Phase 10: hypervisor entries, pid 3,
//     installed before the attacker's probe every round from the next round on).
//     decoy code (SW9:8): 0 off, 1 x0.5, 2 x1, 3 x2 (the PoC decoy site's footprint, capped at 8 per set)
//   * scenario (SW4): 0 benign = MGPUSim's victim-alone run at that k, no attacker; 1 attack = MGPUSim's
//     liverekeyprobe victim with the attacker tenant on the board
// Checks: every recorded hit must hit (unless the decoy is armed: then it counts as a decoy-caused walk),
// benign stream also checks akita's set; at the end 11 totals must equal the model (tools/p11loop.py).
//
// SW3:0 on HEX: 0 mismatches 1 rounds 2 victim walks 3 probe contention total 4 re-keys 5 flushed
//   6 alarm rounds 7 victim-channel alarms 8 first alarm round 9 attacker-channel alarms A run cycles
//   B decoy installs C victim entries evicted by the decoy D cross-tenant evictions E decoy-caused walks F sig
// KEY0 start, KEY1 clear. LEDR0 PASS 1 running 2 done 3 alarm 4 re-key 5 decoy armed 6 attacker unit
//   7 heartbeat 8 decoy unit busy 9 FAIL
// JTAG (ISSP "P11"): sources [0] remote [1] start [7:2] cfg [20:8] read address
//   [12] = 0 probe matrix word {round 7, 8-set group 5} = 8 x 4 bits; 1 round record [6:0]
`timescale 1ns/1ps
module top_p11 #(
    parameter NEV       = 65536,         // event ROM depth (all streams of this build)
    parameter NPG       = 2048,          // distinct 64 KB pages of the GEMM (page dictionary)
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
    (* ramstyle = "M10K" *) reg [26:0] esrom [0:2047];         // attacker region {set, way index}
    (* ramstyle = "M10K" *) reg [26:0] drom  [0:511];          // decoy regions {decoy set index 6, way 3}
    reg [11:0]  dtab  [0:255];                                  // {strength 2, index 6} -> {set 8, count 4}
    reg [41:0]  strom [0:15];                                   // per {scenario, k code}: {att, timer, base, len}
    reg [191:0] gold  [0:63];
    initial begin
        $readmemh("rom/ev11.hex",   evrom);
        $readmemh("rom/pg11.hex",   pdict);
        $readmemh("rom/keys11.hex", krom);
        $readmemh("rom/es11.hex",   esrom);
        $readmemh("rom/dr11.hex",   drom);
        $readmemh("rom/dt11.hex",   dtab);
        $readmemh("rom/st11.hex",   strom);
        $readmemh("rom/gold11.hex", gold);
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
               S_FLW=5'd24, S_DONEC=5'd25, S_DONE=5'd26,
               S_AA=5'd27, S_AQ=5'd28, S_AW=5'd29;              // attacker unit (prime / probe loop)
    localparam S_DXA=6'd32, S_DXB=6'd33, S_DXC=6'd34, S_DXQ=6'd35, S_DXW=6'd36,   // decoy unit
               S_PRB=6'd37, S_DET2=6'd38, S_DET2W=6'd39;
    reg [5:0]  state = S_IDLE;
    reg [5:0]  cfg   = 0;
    reg [AW-1:0] ptr = 0;
    reg [19:0] cnt = 0, len = 0;
    reg [6:0]  epoch = 0, rnd = 0;               // rnd = round being filled (0-based)
    reg        pt_ok = 1'b0, have = 1'b0, timer = 1'b0, pend = 1'b0, aprobe = 1'b0, att = 1'b0, darm = 1'b0;
    reg [7:0]  aset = 0;  reg [2:0] aidx = 0;  reg [5:0] aret = 0;  reg [3:0] pcnt = 0;
    reg [5:0]  dk = 0;  reg [2:0] dj = 0;  reg [3:0] dcnt = 0;  reg [7:0] dset = 0;  reg dch = 1'b0;
    reg        a0r = 1'b0;  reg [31:0] sc0r = 0;  reg [11:0] dround = 0;
    reg [31:0] pword = 0;
    reg [19:0] gcnt = 0;
    reg [5:0]  fc = 0;
    wire       c_scn  = cfg[0];                 // 0 benign, 1 attack
    wire [2:0] c_k    = cfg[3:1];               // re-key period code: 0 static, 1 k1, 2 k2, 3 k4, 4 k8, 5 k16, 6 k32, 7 k64
    wire [1:0] c_dec  = cfg[5:4];               // decoy on alarm: 0 off, 1 x0.5, 2 x1, 3 x2
    wire       pol_dc = (c_dec != 2'd0);
    wire [6:0] kmask = (c_k == 3'd1) ? 7'd0  : (c_k == 3'd2) ? 7'd1  : (c_k == 3'd3) ? 7'd3 :
                       (c_k == 3'd4) ? 7'd7  : (c_k == 3'd5) ? 7'd15 : (c_k == 3'd6) ? 7'd31 : 7'd63;
    reg  [7:0] active = 0;
    wire [6:0] rnum   = rnd + 1'b1;

    // event word (40 bits): [39:38] kind | [18:0] gap in FPGA cycles (GPU cycles / 20)
    //   H/F: [37:27] page index -> pdict, [26:19] akita set   R: [19] full   K: [25:19] epoch [37:26] flushed
    reg  [39:0] ew;    always @(posedge clk) ew <= evrom[ptr];
    reg  [32:0] pd;    always @(posedge clk) pd <= pdict[ew[37:27]];
    reg  [41:0] stw;   always @(posedge clk) stw <= strom[{c_scn, c_k}];
    reg  [26:0] er;    always @(posedge clk) er <= esrom[{aset, aidx}];
    reg  [11:0] dq;    always @(posedge clk) dq <= dtab[{c_dec, dk}];
    reg  [26:0] dr;    always @(posedge clk) dr <= drom[{dk, dj}];
    wire        in_att = (state == S_AA) || (state == S_AQ) || (state == S_AW);
    wire        in_dec = (state == S_DXA) || (state == S_DXB) || (state == S_DXC) || (state == S_DXQ) || (state == S_DXW);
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
    wire [1:0]  t_epid;
    wire [11:0] t_flushed;
    tlb_region u_tlb (.clk(clk), .clr(state == S_CLR), .fault_lru(1'b0),
                      .flush(state == S_FL), .flush_pid(2'd1),
                      .req((state == S_REQ) || (state == S_AQ) || (state == S_DXQ)),
                      .req_set(in_att ? aset : in_dec ? dset : set_idx),
                      .req_pid(in_att ? 2'd2 : in_dec ? 2'd3 : pid),
                      .req_region(in_att ? er : in_dec ? dr : ereg), .req_sub((in_att | in_dec) ? 4'd0 : esub),
                      .req_op(in_att ? (aprobe ? 2'd1 : 2'd2) : in_dec ? 2'd2 : 2'd0),
                      .busy(t_busy), .done(t_done), .hit(t_hit), .subfill(t_sub),
                      .evict_valid(t_ev), .evict_cross(t_cross), .evict_pid(t_epid), .flushed(t_flushed));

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
    wire        in_det = (state == S_DET) || (state == S_DETW) || (state == S_DET2) || (state == S_DET2W);
    wire [5:0]  f_raddr = in_det ? d_addr : set_idx[7:2];
    reg  [15:0] f_q;
    always @(posedge clk) f_q <= fram[f_raddr];
    wire [3:0]  f_old = f_q[4*set_idx[1:0] +: 4];
    wire [3:0]  f_new = (f_old == 4'hF) ? 4'hF : f_old + 1'b1;
    reg  [15:0] f_wd;
    always @* begin f_wd = f_q; f_wd[4*set_idx[1:0] +: 4] = f_new; end
    wire        f_we_inc = (state == S_WAIT) && need_walk && victim;
    always @(posedge clk) if (f_we_inc || state == S_FC) fram[(state == S_FC) ? fc : set_idx[7:2]] <= (state == S_FC) ? 16'd0 : f_wd;

    // ---------------- other tenant's per-set TLB accesses this round (ch 1), saturating at 15 ----------------
    reg [3:0] acnt [0:255];
    integer ai;
    initial for (ai = 0; ai < 256; ai = ai + 1) acnt[ai] = 4'd0;
    always @(posedge clk) begin
        if (state == S_FC && fc == 6'd0) begin
            for (ai = 0; ai < 256; ai = ai + 1) acnt[ai] <= 4'd0;
        end else if (state == S_AW && t_done && acnt[aset] != 4'hF) acnt[aset] <= acnt[aset] + 1'b1;
    end
    reg  [15:0] a_q;
    always @(posedge clk) a_q <= {acnt[{d_addr, 2'd3}], acnt[{d_addr, 2'd2}], acnt[{d_addr, 2'd1}], acnt[{d_addr, 2'd0}]};

    // ---------------- round records ----------------
    (* ramstyle = "M10K" *) reg [39:0] rrec [0:127];       // {epoch 7, alarm ch0, alarm ch1, walks 16, decoy installs 12, 2'b0}
    reg [11:0] rfl [0:127];                                // flushed at the end of the round
    reg [39:0] rrec_q; reg [11:0] rfl_q;
    (* ramstyle = "M10K" *) reg [31:0] pram [0:4095];        // probe matrix: {round, 8-set group} x 4 bits
    reg [31:0] pq;  always @(posedge clk) pq <= pram[rd_addr[11:0]];
    always @(posedge clk) begin rrec_q <= rrec[rd_addr[6:0]]; rfl_q <= rfl[rd_addr[6:0]]; end

    // ---------------- live detector (Phase 7) ----------------
    wire        d_done, d_alarm, d_busy;
    wire [31:0] d_score;
    wire [7:0]  d_N;
    wire [11:0] d_S;
    wire [6:0]  d_D;
    live_det2 u_det (.clk(clk), .rst_run(state == S_CLR), .go((state == S_DET) || (state == S_DET2)),
                    .steer(state == S_DET), .ch(state == S_DET2), .warm(1'b1), .hwin(1'b1),
                    .fr_addr(d_addr), .fr_data(dch ? a_q : f_q),
                    .done(d_done), .alarm(d_alarm), .score(d_score), .N(d_N), .Sk_o(d_S), .Dk_o(d_D), .busy(d_busy));

    reg [191:0] g_q; always @(posedge clk) g_q <= gold[cfg];

    // ---------------- counters ----------------
    reg [23:0] mism = 0, rounds = 0, walks = 0, hits = 0, rekeys = 0, flsum = 0, alarms = 0, falarms = 0,
               first = 0, react = 0, cycles = 0, werr = 0, dmax = 0, wcyc = 0,
               al1 = 0, dins = 0, vevd = 0, aevd = 0, hmiss = 0, dcyc = 0;
    reg [15:0] ptot = 0, xpid = 0;
    reg [31:0] sig = 0;
    reg [15:0] wrow = 0;
    reg [23:0] dcur = 0;
    reg        react_on = 1'b0, reacted = 1'b0, last_alarm = 1'b0, rfull = 1'b0;
    integer i;

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE;
            {mism, rounds, walks, hits, rekeys, flsum, alarms, falarms, first, react, cycles, werr, dmax, wcyc} <= 0;
            {al1, dins, vevd, aevd, hmiss, dcyc} <= 0;
            sig <= 0; ptot <= 0; xpid <= 0;
        end else begin
            if (state >= S_FC && state <= S_FLW) cycles <= cycles + 1'b1;
            if (in_dec) dcyc <= dcyc + 1'b1;
            if (state == S_WALK || state == S_WALKW) wcyc <= wcyc + 1'b1;
            if (react_on && !reacted) react <= react + 1'b1;
            case (state)
                S_IDLE, S_DONE: if (start_pulse) begin
                    cfg <= sel_cfg; epoch <= 0; rnd <= 0; have <= 1'b0; fc <= 0; active <= 0;
                    {mism, rounds, walks, hits, rekeys, flsum, alarms, falarms, first, react, cycles, werr, dmax, wcyc} <= 0;
            {al1, dins, vevd, aevd, hmiss, dcyc} <= 0;
                    sig <= 0; ptot <= 0; xpid <= 0; react_on <= 1'b0; reacted <= 1'b0; last_alarm <= 1'b0; wrow <= 0;
                    darm <= 1'b0;
                    state <= S_CLR;
                end
                S_CLR:  state <= S_CLRW;
                S_CLRW: state <= S_CLRB;
                S_CLRB: if (!t_busy) state <= pt_ok ? S_ST0 : S_PTI;
                S_PTI:  state <= S_PTIW;
                S_PTIW: if (w_init_done) begin pt_ok <= 1'b1; state <= S_ST0; end
                S_ST0:  state <= S_ST1;                                   // stream table read
                S_ST1:  begin att <= stw[41]; timer <= stw[40]; ptr <= stw[39:20]; len <= stw[19:0]; cnt <= 0; fc <= 0;
                              pend <= 1'b1; state <= S_FC; end                // attacker primes before the first event
                S_FC:   begin fc <= fc + 1'b1; if (fc == 6'd63) state <= S_FETCH; end   // clear this round's counts
                // ---- one event ----
                S_FETCH:  state <= (cnt == len) ? S_DONEC : S_FETCH2;
                S_FETCH2: begin gcnt <= egap; state <= S_GAP; end
                S_GAP:    if (gcnt == 0) state <= S_DEC; else gcnt <= gcnt - 1'b1;  // GPU time between events
                S_DEC: if (pend && ekind != K_K) begin                  // attacker primes first (after any re-key)
                    pend <= 1'b0;
                    if (att) begin aprobe <= 1'b0; aset <= 0; aidx <= 0; aret <= S_DEC; state <= S_AA; end
                end else begin
                    case (ekind)
                        K_H, K_F: state <= S_KEY;
                        K_R: begin                                       // [decoy], [attacker probe], detector
                            rfull <= ew[19]; dround <= 0;
                            if (darm) begin dk <= 0; state <= S_DXA; end else state <= S_PRB;
                        end
                        default: begin                                   // K: re-key recorded by MGPUSim
                            if (!timer) begin
                                epoch <= ew[25:19]; rekeys <= rekeys + 1'b1; state <= S_FL;
                            end else state <= S_NEXT;
                        end
                    endcase
                end
                S_KEY:  state <= S_IDX;
                S_IDX:  state <= S_REQ;
                S_REQ:  state <= S_WAIT;
                S_WAIT: if (t_done) begin
                    if ((!timer && set_idx != eset) || (ekind == K_H && !t_hit && !darm)) mism <= mism + 1'b1;
                    if (ekind == K_H && !t_hit) hmiss <= hmiss + 1'b1;
                    if (need_walk) begin
                        walks <= walks + 1'b1;
                        if (t_ev && t_cross) xpid <= xpid + 1'b1;     // victim fill evicted an attacker entry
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
                S_PRB: begin                                             // attacker probe, if present
                    if (att) begin aprobe <= 1'b1; aset <= 0; aidx <= 0; pcnt <= 0; aret <= S_DET; state <= S_AA; end
                    else state <= S_DET;
                end
                // ---- detector: channel 0 (victim fills), then channel 1 (other tenant's accesses) ----
                S_DET:  begin dcur <= 0; dch <= 1'b0; state <= S_DETW; end
                S_DETW: begin
                    dcur <= dcur + 1'b1;
                    if (d_done) begin a0r <= d_alarm; sc0r <= d_score; dch <= 1'b1; state <= S_DET2; end
                end
                S_DET2: begin dcur <= dcur + 1'b1; state <= S_DET2W; end
                S_DET2W: begin
                    dcur <= dcur + 1'b1;
                    if (d_done) begin
                        if (dcur + 1'b1 > dmax) dmax <= dcur + 1'b1;
                        rounds <= rounds + 1'b1;
                        sig <= {sig[29:0], sig[31:30]} ^ {sc0r[30:0], sc0r[31]} ^ d_score;   // rotl(rotl(sig)^s0)^s1
                        last_alarm <= a0r | d_alarm;
                        rrec[rnd] <= {epoch, a0r, d_alarm, wrow, dround, 2'b00};
                        rfl[rnd]  <= 12'd0;
                        pend      <= 1'b1;                                  // re-prime after this round
                        if (a0r) falarms <= falarms + 1'b1;
                        if (d_alarm) al1 <= al1 + 1'b1;
                        if (a0r | d_alarm) begin
                            alarms <= alarms + 1'b1;
                            if (first == 0) first <= rnum;
                            if (pol_dc) darm <= 1'b1;                       // decoy from the next round on
                        end
                        state <= S_RK;
                    end
                end
                // ---- prevention: the fixed re-key timer (9a stream; exact streams re-key at their K events) ----
                S_RK: begin
                    wrow <= 0;
                    if (timer && rfull && have && wrow != 0) begin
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
                    if (!timer) begin
                        if (t_flushed != ew[37:26] && !darm) mism <= mism + 1'b1;   // the decoy may have evicted victim entries
                        rfl[rnd - 1'b1] <= t_flushed;                      // K follows the R of its round
                        state <= S_NEXT;
                    end else begin
                        rfl[rnd] <= t_flushed;
                        rnd <= rnd + 1'b1; fc <= 0; ptr <= ptr + 1'b1; cnt <= cnt + 1'b1; state <= S_FC;
                    end
                end
                // ---- decoy unit: the decoy footprint, install-if-missing (pid 3), before the probe ----
                S_DXA: state <= S_DXB;                                   // dq <= dtab[{strength, dk}]
                S_DXB: begin
                    dset <= dq[11:4]; dcnt <= dq[3:0]; dj <= 0;
                    if (dq[3:0] == 4'd0) begin
                        if (dk == 6'd63) state <= S_PRB; else begin dk <= dk + 1'b1; state <= S_DXA; end
                    end else state <= S_DXC;
                end
                S_DXC: state <= S_DXQ;                                   // dr <= drom[{dk, dj}]
                S_DXQ: state <= S_DXW;
                S_DXW: if (t_done) begin
                    if (!t_hit) begin dins <= dins + 1'b1; dround <= dround + 1'b1; end
                    if (t_ev && t_epid == 2'd1) vevd <= vevd + 1'b1;
                    if (t_ev && t_epid == 2'd2) aevd <= aevd + 1'b1;
                    if ({1'b0, dj} + 4'd1 == dcnt) begin
                        if (dk == 6'd63) state <= S_PRB; else begin dk <= dk + 1'b1; state <= S_DXA; end
                    end else begin dj <= dj + 1'b1; state <= S_DXC; end
                end
                // ---- attacker unit: one region per step, 256 sets x 8 ways ----
                S_AA: state <= S_AQ;                                     // er <= esrom[{aset, aidx}]
                S_AQ: state <= S_AW;
                S_AW: if (t_done) begin
                    if (aidx == 3'd7) begin
                        if (aprobe) begin
                            pword <= {pcnt + {3'd0, ~t_hit}, pword[31:4]};
                            ptot  <= ptot + pcnt + {3'd0, ~t_hit};
                            if (aset[2:0] == 3'd7) pram[{rnd, aset[7:3]}] <= {pcnt + {3'd0, ~t_hit}, pword[31:4]};
                        end
                        pcnt <= 0; aidx <= 0; aset <= aset + 1'b1;
                        state <= (aset == 8'd255) ? aret : S_AA;
                    end else begin
                        if (aprobe && !t_hit) pcnt <= pcnt + 1'b1;
                        aidx <= aidx + 1'b1; state <= S_AA;
                    end
                end
                // ---- end: totals vs golden ----
                S_DONEC: begin
                    if (g_q != {walks, flsum, rounds[7:0], sig, ptot, xpid, dins, vevd[15:0], hmiss[15:0],
                                falarms[7:0], al1[7:0]}) mism <= mism + 1'b1;
                    state <= S_DONE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // ---------------- display ----------------
    reg [23:0] shown;
    always @* case (sw_s2[3:0])
        4'h0: shown = mism;    4'h1: shown = rounds;  4'h2: shown = walks;   4'h3: shown = {8'd0, ptot};
        4'h4: shown = rekeys;  4'h5: shown = flsum;   4'h6: shown = alarms;  4'h7: shown = falarms;
        4'h8: shown = first;   4'h9: shown = al1;     4'hA: shown = cycles;  4'hB: shown = dins;
        4'hC: shown = vevd;    4'hD: shown = {8'd0, xpid}; 4'hE: shown = hmiss; default: shown = sig[23:0];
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
    wire [63:0] rd_data = rd_addr[12] ? {12'd0, rfl_q, rrec_q} : {32'd0, pq};
    // probe word (LSB first): 15 counters x 24 [359:0] = mism, rounds, walks, rekeys, flushed, alarm rounds,
    //   victim-channel alarms, attacker-channel alarms, first alarm, decoy installs, victim evicted by decoy,
    //   attacker evicted by decoy, decoy-caused walks, run cycles, decoy cycles | ptot [375:360] | xpid [391:376] |
    //   run_count [399:392] | done 400 | pass 401 | fail 402 | cfg [408:403] | sig [440:409] | read data [504:441]
    wire [504:0] probe = {rd_data, sig, cfg, done & ~pass, pass, done, run_count, xpid, ptot,
                          dcyc, cycles, hmiss, aevd, vevd, dins, first, al1, falarms,
                          alarms, flsum, rekeys, walks, rounds, mism};
`ifdef SIM
    reg [20:0] sim_src = 0;
    assign src = sim_src;
`else
    altsource_probe #(
        .sld_auto_instance_index("YES"), .sld_instance_index(0), .instance_id("P11"),
        .probe_width(505), .source_width(21), .source_initial_value("0"),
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
    assign LEDR[5] = darm;
    assign LEDR[6] = in_att;
    assign LEDR[7] = hb[25];
    assign LEDR[8] = in_dec;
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
