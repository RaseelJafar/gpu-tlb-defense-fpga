// top_p10.v - Phase 10: the PoC's reactive deception (decoy) with real TLB entries
//
// Three tenants share the 256 x 8 region TLB (tlb_region.v, true LRU, as Phases 3-9):
//   pid 1 victim   : installs c[s] regions in set s - one PoC website fingerprint (vic10.hex)
//   pid 2 attacker : Prime+Probe with its eviction sets (as Phase 9a): prime all 256 x 8, probe read-only
//   pid 3 decoy    : hypervisor-owned entries installed by the decoy unit after an alarm - the PoC's
//                    injection (deceive/deception.py) made physical: d[s] >= 0 entries, at most 8 per set
// One observation: clear TLB -> prime -> victim -> [decoy] -> probe -> one 256 x 4-bit contention row.
// The attacker's row is then min(c + d, 8) per set: the PoC's additive model, here produced by LRU eviction.
// Cost counted on chip: decoy entries installed, victim entries the decoy pushed out, decoy cycles.
//
// Switches (latched at KEY0): SW7:4 = cfg  0 clean (500 fingerprints)  1-4 decoy strength 0.25/0.5/1/2
//   (PoC draw A, 480 fingerprints)  5-8 the same strengths, PoC draw B (the audit draw);  9-15 end at once.
//   SW3:0 on HEX: 0 mismatches vs golden  1 fingerprints  2 probe total  3 victim installs  4 decoy installs
//   5 victim entries evicted by the decoy  6 attacker entries evicted by the victim  7 attacker entries evicted
//   by the decoy  8 run cycles  9 decoy cycles  A signature  B..F 0
// KEY0 start, KEY1 clear. LEDR0 PASS 1 running 2 done 5 decoy unit busy 6 attacker busy 7 heartbeat 9 FAIL
// JTAG (ISSP "P10"): sources [0] remote [1] start [5:2] cfg [18:6] read address {fingerprint 9, word 4}
//   -> probe row word = 16 sets x 4 bits.
`timescale 1ns/1ps
module top_p10 #(
    parameter DB_BITS = 19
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
    wire clk = CLOCK_50;
    // SDRAM not used in this phase: keep it deselected and idle
    assign DRAM_ADDR = 13'd0; assign DRAM_BA = 2'd0;
    assign {DRAM_CAS_N, DRAM_RAS_N, DRAM_WE_N, DRAM_CS_N} = 4'b1111;
    assign DRAM_CKE = 1'b0; assign DRAM_CLK = 1'b0; assign {DRAM_LDQM, DRAM_UDQM} = 2'b11;
    assign DRAM_DQ = 16'hzzzz;

    // ---------------- inputs (2-flop synchronisers) ----------------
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
    wire [18:0] src;
    reg  [18:0] src_s1 = 0, src_s2 = 0, src_s3 = 0;
    always @(posedge clk) begin src_s1 <= src; src_s2 <= src_s1; src_s3 <= src_s2; end
    wire        remote  = src_s2[0];
    wire        r_start = src_s2[1] & ~src_s3[1];
    wire [3:0]  sel_cfg = remote ? src_s2[5:2] : sw_s2[7:4];
    wire [12:0] rd_addr = src_s2[18:6];
    wire start_pulse = (k0_prev & ~k0_stable) | r_start;
    wire clear       = ~k1_s[1];

    // ---------------- ROMs ----------------
    (* ramstyle = "M10K" *) reg [3:0]  vrom [0:127999];      // victim fingerprints {obs 9, set 8}
    (* ramstyle = "M10K" *) reg [39:0] drom [0:28671];       // decoy stream
    (* ramstyle = "M10K" *) reg [26:0] rga  [0:2047];        // attacker regions {set, way}
    (* ramstyle = "M10K" *) reg [26:0] rgv  [0:2047];        // victim regions
    (* ramstyle = "M10K" *) reg [26:0] rgd  [0:2047];        // decoy regions
    reg [7:0]   dhs  [0:63];                                  // the decoy site's 45 hot sets
    reg [39:0]  stab [0:15];                                  // per cfg {nobs 9, vfirst 9, dbase 17, on 1}
    reg [175:0] gold [0:15];
    initial begin
        $readmemh("rom/vic10.hex", vrom);
        $readmemh("rom/dec10.hex", drom);
        $readmemh("rom/rga10.hex", rga);
        $readmemh("rom/rgv10.hex", rgv);
        $readmemh("rom/rgd10.hex", rgd);
        $readmemh("rom/dhs10.hex", dhs);
        $readmemh("rom/st10.hex",  stab);
        $readmemh("rom/gold10.hex", gold);
    end

    // ---------------- state ----------------
    localparam S_IDLE=5'd0, S_T0=5'd1, S_T1=5'd2, S_OBS=5'd3, S_CLR=5'd4, S_CLRW=5'd5,
               S_RA=5'd6, S_RQ=5'd7, S_RW=5'd8,                 // one TLB operation (shared loop)
               S_VS=5'd9, S_VS2=5'd10, S_DH=5'd11, S_DH2=5'd12, S_DN=5'd13, S_DN2=5'd14,
               S_PW=5'd15, S_NEXT=5'd16, S_DONEC=5'd17, S_DONE=5'd18, S_PR=5'd19;
    localparam PH_PRIME=3'd0, PH_VIC=3'd1, PH_DHOT=3'd2, PH_DNOISE=3'd3, PH_PROBE=3'd4;
    reg [4:0]  state = S_IDLE;
    reg [2:0]  ph = 0;
    reg [3:0]  cfg = 0;
    reg [8:0]  nobs = 0, vfirst = 0, obs = 0;
    reg [16:0] dptr = 0;
    reg        don = 1'b0;
    reg [7:0]  set = 0;                 // current set
    reg [3:0]  cnt = 0, j = 0;          // entries to install in this set / done so far
    reg [5:0]  hk = 0;                  // decoy hot-set index 0..44
    reg [4:0]  nn = 0, nk = 0;          // noise entries / taken
    reg [3:0]  nw = 0;                  // nibble (hot part, 0..9) or byte (noise part, 0..4) in the word
    reg [3:0]  pc = 0;                  // probe misses in this set
    reg [63:0] pword = 0;

    reg  [39:0] stq;  always @(posedge clk) stq <= stab[cfg];
    reg  [175:0] gq;  always @(posedge clk) gq <= gold[cfg];
    reg  [3:0]  vq;   always @(posedge clk) vq <= vrom[{vfirst + obs, set}];
    reg  [39:0] dq;   always @(posedge clk) dq <= drom[dptr];
    reg  [7:0]  hq;   always @(posedge clk) hq <= dhs[hk];
    wire [10:0] radr = {set, j[2:0]};
    reg  [26:0] raq, rvq, rdq;
    always @(posedge clk) begin raq <= rga[radr]; rvq <= rgv[radr]; rdq <= rgd[radr]; end

    // ---------------- TLB ----------------
    wire t_busy, t_done, t_hit, t_sub, t_ev, t_cross;
    wire [1:0]  t_epid;
    wire [11:0] t_fl;
    wire [1:0]  op_pid = (ph == PH_PRIME || ph == PH_PROBE) ? 2'd2 : (ph == PH_VIC) ? 2'd1 : 2'd3;
    wire [26:0] op_reg = (ph == PH_PRIME || ph == PH_PROBE) ? raq : (ph == PH_VIC) ? rvq : rdq;
    wire [1:0]  op_op  = (ph == PH_PRIME) ? 2'd2 : (ph == PH_PROBE) ? 2'd1 : 2'd0;
    tlb_region u_tlb (.clk(clk), .clr(state == S_CLR), .fault_lru(1'b0), .flush(1'b0), .flush_pid(2'd0),
                      .req(state == S_RQ), .req_set(set), .req_pid(op_pid), .req_region(op_reg),
                      .req_sub(4'd0), .req_op(op_op),
                      .busy(t_busy), .done(t_done), .hit(t_hit), .subfill(t_sub),
                      .evict_valid(t_ev), .evict_cross(t_cross), .evict_pid(t_epid), .flushed(t_fl));

    // ---------------- probe matrix: 512 fingerprints x 16 words x 64 bits ----------------
    (* ramstyle = "M10K" *) reg [63:0] pram [0:8191];
    reg [63:0] prq;  always @(posedge clk) prq <= pram[rd_addr];

    // ---------------- counters ----------------
    reg [23:0] mism = 0, nobs_c = 0, ptot = 0, vins = 0, dins = 0, vevd = 0, aevv = 0, aevd = 0;
    reg [31:0] cycles = 0, dcyc = 0, sig = 0;
    wire in_decoy = (ph == PH_DHOT || ph == PH_DNOISE) && (state != S_IDLE) && (state != S_DONE);

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE;
            {mism, nobs_c, ptot, vins, dins, vevd, aevv, aevd} <= 0; {cycles, dcyc, sig} <= 0;
        end else begin
            if (state != S_IDLE && state != S_DONE) cycles <= cycles + 1'b1;
            if (in_decoy) dcyc <= dcyc + 1'b1;
            case (state)
                S_IDLE, S_DONE: if (start_pulse) begin
                    cfg <= sel_cfg; state <= S_T0;
                    {mism, nobs_c, ptot, vins, dins, vevd, aevv, aevd} <= 0; {cycles, dcyc, sig} <= 0;
                end
                S_T0: state <= S_T1;                                     // stq = stab[cfg]
                S_T1: begin
                    nobs <= stq[35:27]; vfirst <= stq[26:18]; dptr <= stq[17:1]; don <= stq[0];
                    obs <= 0; state <= (stq[35:27] == 0) ? S_DONEC : S_OBS;
                end
                // ---- one fingerprint ----
                S_OBS:  state <= S_CLR;
                S_CLR:  state <= S_CLRW;
                S_CLRW: if (!t_busy) begin ph <= PH_PRIME; set <= 0; j <= 0; state <= S_RA; end
                // ---- shared loop: one TLB operation on (set, j) for the current phase ----
                S_RA: state <= S_RQ;                                     // region ROMs read {set, j}
                S_RQ: state <= S_RW;
                S_RW: if (t_done) begin
                    case (ph)
                        PH_PRIME: begin
                            if (j == 4'd7) begin j <= 0; set <= set + 1'b1;
                                if (set == 8'd255) begin ph <= PH_VIC; state <= S_VS; end else state <= S_RA;
                            end else begin j <= j + 1'b1; state <= S_RA; end
                        end
                        PH_VIC: begin
                            vins <= vins + 1'b1;
                            if (t_ev && t_epid == 2'd2) aevv <= aevv + 1'b1;
                            if (j + 1'b1 == cnt) state <= S_NEXT; else begin j <= j + 1'b1; state <= S_RA; end
                        end
                        PH_DHOT, PH_DNOISE: begin
                            dins <= dins + 1'b1;
                            if (t_ev && t_epid == 2'd1) vevd <= vevd + 1'b1;
                            if (t_ev && t_epid == 2'd2) aevd <= aevd + 1'b1;
                            if (j + 1'b1 == cnt) state <= S_NEXT; else begin j <= j + 1'b1; state <= S_RA; end
                        end
                        default: begin                                   // PH_PROBE: count gone regions
                            if (j == 4'd7) begin
                                pword <= {pc + {3'd0, ~t_hit}, pword[63:4]};
                                ptot  <= ptot + pc + {3'd0, ~t_hit};
                                pc <= 0; j <= 0; set <= set + 1'b1;
                                state <= S_PW;
                            end else begin
                                if (!t_hit) pc <= pc + 1'b1;
                                j <= j + 1'b1; state <= S_RA;
                            end
                        end
                    endcase
                end
                // ---- victim: c = vic[obs][set] entries per set ----
                S_VS:  state <= S_VS2;                                   // vq = vrom[{obs, set}]
                S_VS2: begin cnt <= vq; j <= 0; state <= (vq == 0) ? S_NEXT : S_RA; end
                // ---- decoy, hot sets: 45 nibbles from 5 stream words ----
                S_DH:  state <= S_DH2;                                   // hq = dhs[hk], dq = drom[dptr]
                S_DH2: begin
                    set <= hq; cnt <= dq[4*nw +: 4]; j <= 0;
                    state <= (dq[4*nw +: 4] == 0) ? S_NEXT : S_RA;
                    if (hk == 6'd44) nn <= dq[24:20];                    // noise count in word 4
                end
                // ---- decoy, noise sets: 1 entry each, 5 set numbers per word ----
                S_DN:  state <= S_DN2;
                S_DN2: begin set <= dq[8*nw +: 8]; cnt <= 4'd1; j <= 0; state <= S_RA; end
                // ---- probe: one row word every 16 sets ----
                S_PW: begin
                    if (set[3:0] == 4'd0) begin                          // 16 sets done (set already advanced)
                        pram[{obs, set[7:4] - 4'd1}] <= pword;
                        sig <= {sig[30:0], sig[31]} ^ pword[31:0] ^ pword[63:32];
                    end
                    state <= (set == 8'd0) ? S_PR : S_RA;
                end
                S_PR: begin                                              // fingerprint finished
                    nobs_c <= nobs_c + 1'b1; obs <= obs + 1'b1;
                    state <= (obs + 1'b1 == nobs) ? S_DONEC : S_OBS;
                end
                // ---- advance to the next set / entry of the current phase ----
                S_NEXT: begin
                    case (ph)
                        PH_VIC: begin
                            if (set == 8'd255) begin
                                set <= 0; j <= 0;
                                if (don) begin ph <= PH_DHOT; hk <= 0; nw <= 0; state <= S_DH; end
                                else     begin ph <= PH_PROBE; pc <= 0; state <= S_RA; end
                            end else begin set <= set + 1'b1; state <= S_VS; end
                        end
                        PH_DHOT: begin
                            if (hk == 6'd44) begin                       // dense part done: noise words follow
                                dptr <= dptr + 1'b1; nk <= 0; nw <= 0;
                                if (nn == 0) begin ph <= PH_PROBE; set <= 0; j <= 0; pc <= 0; state <= S_RA; end
                                else begin ph <= PH_DNOISE; state <= S_DN; end
                            end else begin
                                hk <= hk + 1'b1;
                                if (nw == 4'd9) begin nw <= 0; dptr <= dptr + 1'b1; end else nw <= nw + 1'b1;
                                state <= S_DH;
                            end
                        end
                        default: begin                                   // PH_DNOISE
                            if (nk + 1'b1 == nn) begin
                                dptr <= dptr + 1'b1;                     // next fingerprint's stream
                                ph <= PH_PROBE; set <= 0; j <= 0; pc <= 0; state <= S_RA;
                            end else begin
                                nk <= nk + 1'b1;
                                if (nw == 4'd4) begin nw <= 0; dptr <= dptr + 1'b1; end else nw <= nw + 1'b1;
                                state <= S_DN;
                            end
                        end
                    endcase
                end
                S_DONEC: begin
                    if (gq != {ptot, vins, dins, vevd, aevv, aevd, sig}) mism <= mism + 1'b1;
                    state <= S_DONE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // ---------------- display ----------------
    reg [23:0] shown;
    always @* case (sw_s2[3:0])
        4'h0: shown = mism;   4'h1: shown = nobs_c; 4'h2: shown = ptot;  4'h3: shown = vins;
        4'h4: shown = dins;   4'h5: shown = vevd;   4'h6: shown = aevv;  4'h7: shown = aevd;
        4'h8: shown = cycles[23:0]; 4'h9: shown = dcyc[23:0]; 4'hA: shown = sig[23:0]; default: shown = 24'd0;
    endcase
    hex7seg h0 (.x(shown[3:0]),   .seg(HEX0));
    hex7seg h1 (.x(shown[7:4]),   .seg(HEX1));
    hex7seg h2 (.x(shown[11:8]),  .seg(HEX2));
    hex7seg h3 (.x(shown[15:12]), .seg(HEX3));
    hex7seg h4 (.x(shown[19:16]), .seg(HEX4));
    hex7seg h5 (.x(shown[23:20]), .seg(HEX5));

    wire done = (state == S_DONE);
    wire pass = done & (mism == 0) & (nobs_c != 0);
    reg  [7:0] run_count = 0;  reg was_done = 1'b0;
    always @(posedge clk) begin was_done <= done; if (done && !was_done) run_count <= run_count + 1'b1; end
    // probe word (LSB first): 8 counters x 24 [191:0] = mism, fingerprints, probe total, victim installs,
    //   decoy installs, victim evicted by decoy, attacker evicted by victim, attacker evicted by decoy |
    //   cycles [223:192] | decoy cycles [255:224] | sig [287:256] | run_count [295:288] | done 296 | pass 297 |
    //   fail 298 | cfg [302:299] | read data [366:303]
    wire [366:0] probe = {prq, cfg, done & ~pass, pass, done, run_count, sig, dcyc, cycles,
                          aevd, aevv, vevd, dins, vins, ptot, nobs_c, mism};
`ifdef SIM
    reg [18:0] sim_src = 0;
    assign src = sim_src;
`else
    altsource_probe #(
        .sld_auto_instance_index("YES"), .sld_instance_index(0), .instance_id("P10"),
        .probe_width(367), .source_width(19), .source_initial_value("0"),
        .enable_metastability("NO")
    ) u_issp (.probe(probe), .source(src));
`endif

    reg [25:0] hb = 0;
    always @(posedge clk) hb <= hb + 1'b1;
    assign LEDR[0] = pass;
    assign LEDR[1] = ~done & (state != S_IDLE);
    assign LEDR[2] = done;
    assign LEDR[4:3] = 2'b00;
    assign LEDR[5] = in_decoy;
    assign LEDR[6] = (ph == PH_PRIME || ph == PH_PROBE) & ~done & (state != S_IDLE);
    assign LEDR[7] = hb[25];
    assign LEDR[8] = 1'b0;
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
