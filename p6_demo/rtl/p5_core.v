// p5_core.v - (Phase 6 copy: only the ROM depths became parameters) Phase 5: the Phase Two fused detector (honeypot + Layer C rhythm + fusion)
// computed on the FPGA, round by round, on the recorded Phase Two traces.
//
// For every trace (42), view (raw / steered) and Layer-A flag (0 / 1), and for every
// round prefix k = 1..rounds, the core
//   1. reads the 256-set fill row T[k-1] (64 x 16-bit words, 4-bit cells, cap 8) and
//      reduces it to S = sum over sets and D = sum over the 8 dark sets
//      (steered benign view: dark sets zeroed, as SteeredWorkload does);
//   2. Layer C: 9 DFT bins (slice frequency N/20 and 2 harmonics, +-1 bin) of the
//      mean-removed timeline, energy / total (Parseval), clip at 1   -> Cq  (Q24)
//   3. honeypot: mean dark-set fill / 8                               -> Hq  (Q24)
//   4. fuse: 15*A + 20*B + 35*C + 30*H  (B from host ROM)  vs  100*threshold
//   5. compares the score with the golden score and the alarm with the PoC alarm.
// Fault switches (negative controls): period19 (wrong slice period), hpoff (honeypot
// forced to 0), nomean (no mean removal, DC leaks into the bins).
// warm (SW4): 0 = PoC rule (Layer C counts from round 8, as Phase Two)
//             1 = 60-round warm-up for Layer C drives every alarm decision
//                 (Layer C finding, 22 Nov). Scores and the signature do not change.
module p5_core #(
    parameter NTR   = 42,
    parameter NRUN  = 168,
    parameter [31:0] THR = 32'd655317811,   // ceil(0.3905998530036334 * 100 * 2^24), from golden_meta.json
    parameter W60   = 60,
    // ROM depths (Phase 6: the trimmed trace set; the defaults are the full Phase 5 set)
    parameter NTROM = 125056,
    parameter NTW   = 8228,
    parameter NBQ   = 5138,
    parameter NGOLD = 10276
)(
    input  wire        clk,
    input  wire        rst,
    input  wire        start,          // one-cycle pulse
    input  wire        f_period19,
    input  wire        f_hpoff,
    input  wire        f_nomean,
    input  wire        warm,           // 1 = alarms use the 60-round warm-up score sc60
    input  wire [7:0]  rsel,           // run record to read
    output reg  [52:0] rrec,           // {rounds7, final_score31, final_alarm1, first60_7, first7}
    output reg         busy,
    output reg         done,
    output reg         last_alarm,
    output wire        in_dft,
    output wire        in_div,
    output wire        atk_run,
    output reg  [31:0] c_pref, c_smis, c_amis, c_runs,
    output reg  [31:0] c_benf, c_atkf, c_afif, c_benany,
    output reg  [31:0] c_ben60, c_atklat, c_afilat, c_bins,
    output reg  [31:0] c_cyc, c_dmax, c_davg, c_sig
);
    // ---------------- ROMs / RAMs ----------------
    (* ramstyle = "M10K" *) reg [33:0] ttab [0:NTR-1];
    (* ramstyle = "M10K" *) reg [15:0] trom [0:NTROM-1];
    (* ramstyle = "M10K" *) reg [37:0] twr  [0:NTW-1];
    (* ramstyle = "M10K" *) reg [24:0] bqr  [0:NBQ-1];
    (* ramstyle = "M10K" *) reg [32:0] gold [0:NGOLD-1];   // {alarm60, alarm, score[30:0]}
    (* ramstyle = "M10K" *) reg [11:0] sbuf [0:127];
    (* ramstyle = "M10K" *) reg [52:0] runs [0:NRUN-1];
    initial begin
        $readmemh("rom/ttab.hex", ttab);
        $readmemh("rom/trom.hex", trom);
        $readmemh("rom/tw.hex",   twr);
        $readmemh("rom/bq.hex",   bqr);
        $readmemh("rom/gold.hex", gold);
    end

    localparam S_IDLE=0, S_TLD=1, S_TLD2=2, S_RSTART=3, S_ROW=4, S_ROWD=5, S_PREP1=6, S_PREP2=7,
               S_PREP3=8, S_BIN=9, S_BIN2=10, S_DFT=11, S_RND=12, S_SQ1=13, S_SQ2=14, S_SQ3=15,
               S_NBIN=16, S_CD0=17, S_CD1=18, S_CDL=19, S_HD0=20, S_HDL=21, S_SC=22, S_CHK=23,
               S_REND=24, S_NEXT=25, S_AVG=26, S_AVGL=27, S_DONE=28, S_CDC=29, S_CDE=30;
    reg [4:0] st;

    // run context
    reg [5:0]  t;            // trace
    reg        steer, A;
    reg [1:0]  cls;
    reg [6:0]  rows;
    reg [11:0] rbase;
    reg [12:0] bqb;
    reg [6:0]  kk;           // rows already processed (prefix N = kk+1 after the row)
    reg [13:0] gidx;
    reg [7:0]  ridx;
    reg        fp19, fhp, fnm, wrm;

    // ---------------- ROM ports (address from registers, registered data) ----------------
    reg  [33:0] ttab_q;
    always @(posedge clk) ttab_q <= ttab[t];

    reg  [6:0]  w;                                          // word in row, 0..64
    wire [16:0] trom_a = {rbase + kk, 6'd0} + w[5:0];
    reg  [15:0] trom_q;
    always @(posedge clk) trom_q <= trom[trom_a];

    wire [12:0] bq_a = bqb + (steer ? rows : 7'd0) + kk;
    reg  [24:0] bq_q;
    always @(posedge clk) bq_q <= bqr[bq_a];

    reg  [32:0] gold_q;
    always @(posedge clk) gold_q <= gold[gidx];

    reg  [6:0]  n_i;                                        // DFT issue index
    reg  [6:0]  m;                                          // phase index n*b mod N
    reg  [13:0] twb;                                        // twiddle base for N
    reg  [37:0] tw_q;
    reg  [11:0] sb_q;
    always @(posedge clk) begin tw_q <= twr[twb + m]; sb_q <= sbuf[n_i]; end

    always @(posedge clk) rrec <= runs[rsel];
    // RAM write ports (kept outside the FSM block so they infer as M10K)
    wire        sb_we = (st == S_ROWD);
    wire [11:0] sb_wd = (steer && cls == 2'd0) ? rs - rd : rs;
    always @(posedge clk) if (sb_we) sbuf[kk] <= sb_wd;
    wire        rn_we = (st == S_REND);
    always @(posedge clk) if (rn_we) runs[ridx] <= {rows, score[30:0], (sa >= THR), first60, first};

    // ---------------- row reduction ----------------
    function isdark(input [7:0] s);
        isdark = (s==8'd26)||(s==8'd43)||(s==8'd66)||(s==8'd95)||(s==8'd234)||(s==8'd243)||(s==8'd244)||(s==8'd247);
    endfunction
    function [3:0] cap8(input [3:0] v); cap8 = (v > 4'd8) ? 4'd8 : v; endfunction
    reg        rv;            // trom_q valid
    reg [5:0]  wd;            // word index of trom_q
    reg [11:0] rs;            // row sum
    reg [6:0]  rd;            // row dark sum
    wire [3:0] v0 = (cls==2'd1) ? 4'd8 : cap8(trom_q[3:0]);
    wire [3:0] v1 = (cls==2'd1) ? 4'd8 : cap8(trom_q[7:4]);
    wire [3:0] v2 = (cls==2'd1) ? 4'd8 : cap8(trom_q[11:8]);
    wire [3:0] v3 = (cls==2'd1) ? 4'd8 : cap8(trom_q[15:12]);
    wire [7:0] sb0 = {wd, 2'd0};
    wire [5:0] wsum = v0 + v1 + v2 + v3;
    wire [5:0] dsumw = (isdark(sb0)      ? v0 : 4'd0) + (isdark(sb0+8'd1) ? v1 : 4'd0)
                     + (isdark(sb0+8'd2) ? v2 : 4'd0) + (isdark(sb0+8'd3) ? v3 : 4'd0);

    // ---------------- prefix statistics ----------------
    reg [11:0] Sk;
    reg [6:0]  Dk;
    reg [17:0] s1;            // sum S
    reg [29:0] s2;            // sum S^2
    reg signed [19:0] alt;    // sum (-1)^n S
    reg [13:0] dsum;
    reg [7:0]  N;
    reg [37:0] p1;            // N*s2
    reg [35:0] p2, p3;        // s1^2, alt^2
    reg [39:0] tot2;
    reg        t2zero;

    // ---------------- DFT bins ----------------
    reg [1:0]  h;             // 1..3
    reg [1:0]  d;             // 0..2
    reg signed [8:0] b;
    reg        bvalid;
    wire [7:0] bu = b[7:0];
    wire [19:0] NS = N * sb_q;
    wire [8:0] vNh  = N * h;
    wire [8:0] q20  = fp19 ? vNh / 9'd19 : vNh / 9'd20;
    wire [8:0] r20  = fp19 ? vNh % 9'd19 : vNh % 9'd20;
    wire [5:0] per  = fp19 ? 6'd19 : 6'd20;
    wire [9:0] r2   = {r20, 1'b0};
    wire [8:0] cen  = (r2 < per) ? q20 : (r2 > per) ? q20 + 9'd1 : (q20[0] ? q20 + 9'd1 : q20);

    reg        issuing, pv1, pv2, pv3;
    reg signed [21:0] xs;
    reg signed [18:0] cw, sw;
    reg signed [40:0] pc, ps;
    reg signed [47:0] re, im;
    reg signed [39:0] rr, ri;
    reg [79:0] sq;
    reg [79:0] e;
    wire signed [18:0] tw_c = tw_q[37:19];
    wire signed [18:0] tw_s = tw_q[18:0];

    // ---------------- dividers / score ----------------
    reg [43:0] t1;
    reg [71:0] den;
    reg [81:0] rem;
    reg [24:0] qc;
    reg [5:0]  it;
    reg [24:0] Cq, Hq;
    reg [31:0] hnum;
    reg [7:0]  hrem;
    reg [31:0] score, sc60;
    wire [31:0] sa = wrm ? sc60 : score;          // score that decides the alarm
    wire        gold_al = wrm ? gold_q[32] : gold_q[31];
    reg [6:0]  first, first60;
    reg [31:0] cyc, t0, dsum_cyc;
    reg [31:0] anum; reg [31:0] arem; reg [31:0] aq;

    assign in_dft  = (st == S_DFT);
    assign in_div  = (st >= S_CD0 && st <= S_HDL) || st == S_CDC || st == S_CDE;
    assign atk_run = busy && (cls != 2'd0);

    wire [24:0] ONE = 25'h1000000;

    always @(posedge clk) begin
        if (rst) begin
            st <= S_IDLE; busy <= 0; done <= 0; last_alarm <= 0;
        end else begin
            if (busy) cyc <= cyc + 1;
            case (st)
            S_IDLE: if (start) begin
                busy <= 1; done <= 0; fp19 <= f_period19; fhp <= f_hpoff; fnm <= f_nomean; wrm <= warm;
                t <= 0; gidx <= 0; ridx <= 0; cyc <= 0; dsum_cyc <= 0;
                c_pref <= 0; c_smis <= 0; c_amis <= 0; c_runs <= 0; c_benf <= 0; c_atkf <= 0;
                c_afif <= 0; c_benany <= 0; c_ben60 <= 0; c_atklat <= 0; c_afilat <= 0; c_bins <= 0;
                c_cyc <= 0; c_dmax <= 0; c_davg <= 0; c_sig <= 0;
                steer <= 0; A <= 0; st <= S_TLD;
            end
            S_TLD:  st <= S_TLD2;                     // ttab_q valid next cycle
            S_TLD2: begin
                cls <= ttab_q[33:32]; rows <= ttab_q[31:25]; rbase <= ttab_q[24:13]; bqb <= ttab_q[12:0];
                st <= S_RSTART;
            end
            S_RSTART: begin
                kk <= 0; s1 <= 0; s2 <= 0; alt <= 0; dsum <= 0; first <= 0; first60 <= 0;
                w <= 0; rv <= 0; rs <= 0; rd <= 0; st <= S_ROW;
            end
            // ---- read and reduce one row (64 words) ----
            S_ROW: begin
                if (w < 7'd64) w <= w + 1;
                rv <= (w < 7'd64); wd <= w[5:0];
                if (rv) begin rs <= rs + wsum; rd <= rd + dsumw; end
                if (rv && wd == 6'd63) st <= S_ROWD;
            end
            S_ROWD: begin
                Sk = (steer && cls == 2'd0) ? rs - rd : rs;
                Dk = (steer && cls == 2'd0) ? 7'd0 : rd;
                s1 <= s1 + Sk; s2 <= s2 + Sk*Sk;
                alt <= kk[0] ? alt - $signed({8'd0, Sk}) : alt + $signed({8'd0, Sk});
                dsum <= dsum + Dk; N <= kk + 1; t0 <= cyc;
                st <= S_PREP1;
            end
            S_PREP1: begin
                p1 <= N * s2; p2 <= s1 * s1; p3 <= alt * alt;
                twb <= (N * (N - 8'd1)) / 2 - 14'd28;
                st <= S_PREP2;
            end
            S_PREP2: begin
                t2zero <= (p1 == {2'b0, p2});
                tot2 <= p1 - p2 + (N[0] ? 40'd0 : p3);
                st <= S_PREP3;
            end
            S_PREP3: begin
                if (N < 8 || t2zero) begin Cq <= 0; st <= S_HD0; end
                else begin e <= 0; h <= 1; d <= 0; st <= S_BIN; end
            end
            S_BIN: begin
                b <= $signed({1'b0, cen}) + $signed({7'd0, d}) - 9'sd1;
                st <= S_BIN2;
            end
            S_BIN2: begin
                if (b >= 9'sd1 && b <= $signed({2'b0, N[7:1]})) begin
                    c_bins <= c_bins + 1;
                    re <= 0; im <= 0; n_i <= 0; m <= 0; issuing <= 1; pv1 <= 0; pv2 <= 0; pv3 <= 0;
                    st <= S_DFT;
                end else st <= S_NBIN;
            end
            // ---- DFT of one bin: issue n = 0..N-1, 3-stage pipeline ----
            S_DFT: begin
                // stage 0 -> 1 : addresses (n_i, m) were applied, data valid next cycle
                pv1 <= issuing;
                if (issuing) begin
                    if (n_i == N - 1) issuing <= 0; else n_i <= n_i + 1;
                    m <= ({1'b0, m} + bu >= N) ? {1'b0, m} + bu - N : {1'b0, m} + bu;
                end
                // stage 1: x = N*S - s1
                pv2 <= pv1;
                if (pv1) begin
                    xs <= $signed({2'b0, NS}) - (fnm ? 22'sd0 : $signed({4'd0, s1}));
                    cw <= tw_c; sw <= tw_s;
                end
                // stage 2: products
                pv3 <= pv2;
                if (pv2) begin pc <= xs * cw; ps <= xs * sw; end
                // stage 3: accumulate
                if (pv3) begin re <= re + pc; im <= im + ps; end
                if (!issuing && !pv1 && !pv2 && !pv3) st <= S_RND;
            end
            S_RND: begin
                rr <= (re + 48'sd128) >>> 8;
                ri <= (im + 48'sd128) >>> 8;
                st <= S_SQ1;
            end
            S_SQ1: begin sq <= rr * rr; st <= S_SQ2; end
            S_SQ2: begin e <= e + sq; sq <= ri * ri; st <= S_SQ3; end
            S_SQ3: begin e <= e + sq; st <= S_NBIN; end
            S_NBIN: begin
                if (d == 2'd2) begin
                    d <= 0;
                    if (h == 2'd3) st <= S_CD0; else begin h <= h + 1; st <= S_BIN; end
                end else begin d <= d + 1; st <= S_BIN; end
            end
            // ---- C = min(1, 2e / (tot2 * N^2 * 2^18)) in Q24 ----
            S_CD0: begin t1 <= tot2 * N; st <= S_CD1; end
            S_CD1: begin
                den <= (t1 * N) << 18;
                rem <= {e, 1'b0};
                st <= S_CDC;
            end
            S_CDC: begin
                if (rem >= {10'd0, den}) begin Cq <= ONE; st <= S_HD0; end
                else begin qc <= 0; it <= 0; st <= S_CDL; end
            end
            S_CDL: begin                                  // 24 restoring steps
                if ((rem << 1) >= {10'd0, den}) begin rem <= (rem << 1) - den; qc <= {qc[23:0], 1'b1}; end
                else begin rem <= rem << 1; qc <= {qc[23:0], 1'b0}; end
                if (it == 6'd23) st <= S_CDE; else it <= it + 1;
            end
            S_CDE: begin Cq <= qc; st <= S_HD0; end
            // ---- H = (dsum << 18) / N ----
            S_HD0: begin hnum <= {dsum, 18'd0}; hrem <= 0; it <= 0; st <= S_HDL; end
            S_HDL: begin
                if ({hrem[6:0], hnum[31]} >= N) begin
                    hrem <= {hrem[6:0], hnum[31]} - N; hnum <= {hnum[30:0], 1'b1};
                end else begin
                    hrem <= {hrem[6:0], hnum[31]}; hnum <= {hnum[30:0], 1'b0};
                end
                if (it == 6'd31) st <= S_SC; else it <= it + 1;
            end
            S_SC: begin
                Hq = fhp ? 25'd0 : hnum[24:0];
                score <= (A ? {4'd15, 24'd0} : 32'd0) + 32'd20 * bq_q + 32'd35 * Cq + 32'd30 * Hq;
                sc60  <= (A ? {4'd15, 24'd0} : 32'd0) + 32'd20 * bq_q + ((kk + 1 < W60) ? 32'd0 : 32'd35 * Cq) + 32'd30 * Hq;
                st <= S_CHK;
            end
            S_CHK: begin
                last_alarm <= (sa >= THR);
                if (sa >= THR && first == 0) first <= kk + 1;
                if (sc60 >= THR && first60 == 0) first60 <= kk + 1;
                c_pref <= c_pref + 1;
                if (score != {1'b0, gold_q[30:0]}) c_smis <= c_smis + 1;
                if ((sa >= THR) != gold_al) c_amis <= c_amis + 1;
                c_sig <= {c_sig[30:0], c_sig[31]} ^ score;
                if (cyc - t0 > c_dmax) c_dmax <= cyc - t0;
                dsum_cyc <= dsum_cyc + (cyc - t0);
                gidx <= gidx + 1;
                if (kk + 1 == rows) st <= S_REND;
                else begin kk <= kk + 1; w <= 0; rv <= 0; rs <= 0; rd <= 0; st <= S_ROW; end
            end
            S_REND: begin
                ridx <= ridx + 1; c_runs <= c_runs + 1;
                case (cls)
                2'd0: begin c_benf <= c_benf + (sa >= THR); c_benany <= c_benany + (first != 0); c_ben60 <= c_ben60 + (first60 != 0); end
                2'd1: begin c_atkf <= c_atkf + (sa >= THR); c_atklat <= c_atklat + first; end
                default: begin c_afif <= c_afif + (sa >= THR); c_afilat <= c_afilat + first; end
                endcase
                st <= S_NEXT;
            end
            S_NEXT: begin
                if (!A) begin A <= 1; st <= S_RSTART; end
                else if (!steer) begin A <= 0; steer <= 1; st <= S_RSTART; end
                else begin
                    A <= 0; steer <= 0;
                    if (t == NTR - 1) st <= S_AVG; else begin t <= t + 1; st <= S_TLD; end
                end
            end
            S_AVG: begin anum <= dsum_cyc; arem <= 0; it <= 0; c_cyc <= cyc; st <= S_AVGL; end
            S_AVGL: begin
                if ({arem[30:0], anum[31]} >= c_pref) begin
                    arem <= {arem[30:0], anum[31]} - c_pref; anum <= {anum[30:0], 1'b1};
                end else begin
                    arem <= {arem[30:0], anum[31]}; anum <= {anum[30:0], 1'b0};
                end
                if (it == 6'd31) st <= S_DONE; else it <= it + 1;
            end
            S_DONE: begin c_davg <= anum; busy <= 0; done <= 1; st <= S_IDLE; end
            default: st <= S_IDLE;
            endcase
        end
    end
endmodule
