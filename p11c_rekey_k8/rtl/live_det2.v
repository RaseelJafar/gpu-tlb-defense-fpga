// live_det2.v - Phase 11: the Phase 7 live detector (Phase 5 arithmetic), time-shared by TWO channels.
// One channel per tenant, as a hypervisor would run it per VM: channel 0 = the victim's per-set fills,
// channel 1 = the other tenant's per-set TLB accesses. Each channel keeps its own history (rounds scored,
// prefix sums S1, S2, alternating sum, dark-set sum, and its own row-sum buffer); the datapath, the twiddle
// ROM and the decision rule are shared and unchanged from live_det.v (Phases 7-9):
//   fusion 0.15A + 0.20B + 0.35C + 0.30H, A = 0, B = 0.530, Layer C with the 60-round warm-up,
//   honeypot H over the current round. No synthetic attacker footprint: both rows are real counts.
`timescale 1ns/1ps
module live_det2 #(
    parameter NTW   = 4628,                 // twiddles for N = 8..96
    parameter [31:0] THR = 32'd655317811,   // same threshold as Phase 5
    parameter [24:0] BQ  = 25'd8894903,     // B = 0.530 (Q24)
    parameter W60   = 60
)(
    input  wire        clk,
    input  wire        rst_run,          // pulse: forget all previous rounds
    input  wire        go,               // pulse: score the round now in the fill RAM
    input  wire        steer,            // 1 = steered view (benign dark-set fills not counted)
    input  wire        ch,               // channel scored by this go (0 or 1)
    input  wire        warm,             // 1 = 60-round warm-up rule for Layer C
    input  wire        hwin,             // 1 = honeypot over the current round only
    output wire [5:0]  fr_addr,          // fill RAM read port (word = 4 sets x 4 bits)
    input  wire [15:0] fr_data,          //   data valid one cycle after the address
    output reg         done = 1'b0,      // pulse: results below valid
    output reg         alarm = 1'b0,
    output reg  [31:0] score = 0,
    output reg  [7:0]  N = 0,
    output reg  [11:0] Sk_o = 0,
    output reg  [6:0]  Dk_o = 0,
    output wire        busy
);
    (* ramstyle = "M10K" *) reg [37:0] twr  [0:NTW-1];
    (* ramstyle = "M10K" *) reg [11:0] sbuf [0:255];        // {channel, round}
    initial $readmemh("rom/tw8.hex", twr);

    localparam S_IDLE=0, S_ROW=4, S_ROWD=5, S_PREP1=6, S_PREP2=7, S_PREP3=8, S_BIN=9, S_BIN2=10,
               S_DFT=11, S_RND=12, S_SQ1=13, S_SQ2=14, S_SQ3=15, S_NBIN=16, S_CD0=17, S_CD1=18,
               S_CDL=19, S_HD0=20, S_HDL=21, S_SC=22, S_CHK=23, S_CDC=29, S_CDE=30;
    reg [4:0] st = S_IDLE;
    assign busy = (st != S_IDLE);

    reg [6:0]  kk = 0;                     // rounds already scored
    reg        cls_a = 1'b0, stv, chl = 1'b0;   // cls_a stays 0: no synthetic footprint
    reg [6:0]  kk_c [0:1];
    reg [17:0] s1_c [0:1];
    reg [29:0] s2_c [0:1];
    reg signed [19:0] alt_c [0:1];
    reg [13:0] ds_c [0:1];
    initial begin kk_c[0] = 0; kk_c[1] = 0; s1_c[0] = 0; s1_c[1] = 0; s2_c[0] = 0; s2_c[1] = 0;
                  alt_c[0] = 0; alt_c[1] = 0; ds_c[0] = 0; ds_c[1] = 0; end
    reg [6:0]  w;
    assign fr_addr = w[5:0];

    reg  [6:0]  n_i, m;
    reg  [13:0] twb;
    reg  [37:0] tw_q;
    reg  [11:0] sb_q;
    always @(posedge clk) begin tw_q <= twr[twb + m]; sb_q <= sbuf[{chl, n_i}]; end

    function isdark(input [7:0] s);
        isdark = (s==8'd26)||(s==8'd43)||(s==8'd66)||(s==8'd95)||(s==8'd234)||(s==8'd243)||(s==8'd244)||(s==8'd247);
    endfunction
    function [3:0] cap8(input [3:0] v); cap8 = (v > 4'd8) ? 4'd8 : v; endfunction
    reg        rv;
    reg [5:0]  wd;
    reg [11:0] rs;
    reg [6:0]  rd;
    wire [3:0] v0 = cls_a ? 4'd8 : cap8(fr_data[3:0]);
    wire [3:0] v1 = cls_a ? 4'd8 : cap8(fr_data[7:4]);
    wire [3:0] v2 = cls_a ? 4'd8 : cap8(fr_data[11:8]);
    wire [3:0] v3 = cls_a ? 4'd8 : cap8(fr_data[15:12]);
    wire [7:0] sb0 = {wd, 2'd0};
    wire [5:0] wsum = v0 + v1 + v2 + v3;
    wire [5:0] dsumw = (isdark(sb0)      ? v0 : 4'd0) + (isdark(sb0+8'd1) ? v1 : 4'd0)
                     + (isdark(sb0+8'd2) ? v2 : 4'd0) + (isdark(sb0+8'd3) ? v3 : 4'd0);

    reg [11:0] Sk;
    reg [6:0]  Dk;
    reg [17:0] s1 = 0;
    reg [29:0] s2 = 0;
    reg signed [19:0] alt = 0;
    reg [13:0] dsum = 0;
    reg [37:0] p1;
    reg [35:0] p2, p3;
    reg [39:0] tot2;
    reg        t2zero;

    reg [1:0]  h, d;
    reg signed [8:0] b;
    wire [7:0] bu = b[7:0];
    wire [19:0] NS = N * sb_q;
    wire [8:0] vNh  = N * h;
    wire [8:0] q20  = vNh / 9'd20;
    wire [8:0] r20  = vNh % 9'd20;
    wire [5:0] per  = 6'd20;
    wire [9:0] r2   = {r20, 1'b0};
    wire [8:0] cen  = (r2 < per) ? q20 : (r2 > per) ? q20 + 9'd1 : (q20[0] ? q20 + 9'd1 : q20);

    reg        issuing, pv1, pv2, pv3;
    reg signed [21:0] xs;
    reg signed [18:0] cw, sw;
    reg signed [40:0] pc, ps;
    reg signed [47:0] re, im;
    reg signed [39:0] rr, ri;
    reg [79:0] sq, e;
    wire signed [18:0] tw_c = tw_q[37:19];
    wire signed [18:0] tw_s = tw_q[18:0];

    reg [43:0] t1;
    reg [71:0] den;
    reg [81:0] rem;
    reg [24:0] qc;
    reg [5:0]  it;
    reg [24:0] Cq, Hq;
    reg [31:0] hnum;
    reg [7:0]  hrem;
    reg [31:0] sc60;
    wire [24:0] ONE = 25'h1000000;

    wire        sb_we = (st == S_ROWD);
    wire [11:0] sb_wd = (stv && !cls_a) ? rs - rd : rs;
    always @(posedge clk) if (sb_we) sbuf[{chl, kk}] <= sb_wd;

    always @(posedge clk) begin
        done <= 1'b0;
        if (rst_run) begin
            st <= S_IDLE; kk <= 0; s1 <= 0; s2 <= 0; alt <= 0; dsum <= 0; N <= 0; alarm <= 1'b0;
            kk_c[0] <= 0; kk_c[1] <= 0; s1_c[0] <= 0; s1_c[1] <= 0; s2_c[0] <= 0; s2_c[1] <= 0;
            alt_c[0] <= 0; alt_c[1] <= 0; ds_c[0] <= 0; ds_c[1] <= 0;
        end else case (st)
            S_IDLE: if (go) begin
                stv <= steer; chl <= ch; w <= 0; rv <= 0; rs <= 0; rd <= 0; st <= S_ROW;
                kk <= kk_c[ch]; s1 <= s1_c[ch]; s2 <= s2_c[ch]; alt <= alt_c[ch]; dsum <= ds_c[ch];
            end
            S_ROW: begin
                if (w < 7'd64) w <= w + 1;
                rv <= (w < 7'd64); wd <= w[5:0];
                if (rv) begin rs <= rs + wsum; rd <= rd + dsumw; end
                if (rv && wd == 6'd63) st <= S_ROWD;
            end
            S_ROWD: begin
                Sk = (stv && !cls_a) ? rs - rd : rs;
                Dk = (stv && !cls_a) ? 7'd0 : rd;
                Sk_o <= Sk; Dk_o <= Dk;
                s1 <= s1 + Sk; s2 <= s2 + Sk*Sk;
                alt <= kk[0] ? alt - $signed({8'd0, Sk}) : alt + $signed({8'd0, Sk});
                dsum <= dsum + Dk; N <= kk + 1;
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
            S_BIN: begin b <= $signed({1'b0, cen}) + $signed({7'd0, d}) - 9'sd1; st <= S_BIN2; end
            S_BIN2: begin
                if (b >= 9'sd1 && b <= $signed({2'b0, N[7:1]})) begin
                    re <= 0; im <= 0; n_i <= 0; m <= 0; issuing <= 1; pv1 <= 0; pv2 <= 0; pv3 <= 0;
                    st <= S_DFT;
                end else st <= S_NBIN;
            end
            S_DFT: begin
                pv1 <= issuing;
                if (issuing) begin
                    if (n_i == N - 1) issuing <= 0; else n_i <= n_i + 1;
                    m <= ({1'b0, m} + bu >= N) ? {1'b0, m} + bu - N : {1'b0, m} + bu;
                end
                pv2 <= pv1;
                if (pv1) begin xs <= $signed({2'b0, NS}) - $signed({4'd0, s1}); cw <= tw_c; sw <= tw_s; end
                pv3 <= pv2;
                if (pv2) begin pc <= xs * cw; ps <= xs * sw; end
                if (pv3) begin re <= re + pc; im <= im + ps; end
                if (!issuing && !pv1 && !pv2 && !pv3) st <= S_RND;
            end
            S_RND: begin rr <= (re + 48'sd128) >>> 8; ri <= (im + 48'sd128) >>> 8; st <= S_SQ1; end
            S_SQ1: begin sq <= rr * rr; st <= S_SQ2; end
            S_SQ2: begin e <= e + sq; sq <= ri * ri; st <= S_SQ3; end
            S_SQ3: begin e <= e + sq; st <= S_NBIN; end
            S_NBIN: begin
                if (d == 2'd2) begin
                    d <= 0;
                    if (h == 2'd3) st <= S_CD0; else begin h <= h + 1; st <= S_BIN; end
                end else begin d <= d + 1; st <= S_BIN; end
            end
            S_CD0: begin t1 <= tot2 * N; st <= S_CD1; end
            S_CD1: begin den <= (t1 * N) << 18; rem <= {e, 1'b0}; st <= S_CDC; end
            S_CDC: begin
                if (rem >= {10'd0, den}) begin Cq <= ONE; st <= S_HD0; end
                else begin qc <= 0; it <= 0; st <= S_CDL; end
            end
            S_CDL: begin
                if ((rem << 1) >= {10'd0, den}) begin rem <= (rem << 1) - den; qc <= {qc[23:0], 1'b1}; end
                else begin rem <= rem << 1; qc <= {qc[23:0], 1'b0}; end
                if (it == 6'd23) st <= S_CDE; else it <= it + 1;
            end
            S_CDE: begin Cq <= qc; st <= S_HD0; end
            // ---- H: PoC mean over all rounds (dsum << 18) / N, or the current round (Dk << 18) ----
            S_HD0: begin
                if (hwin) begin hnum <= {11'd0, Dk_o, 18'd0}; st <= S_SC; end
                else begin hnum <= {dsum, 18'd0}; hrem <= 0; it <= 0; st <= S_HDL; end
            end
            S_HDL: begin
                if ({hrem[6:0], hnum[31]} >= N) begin
                    hrem <= {hrem[6:0], hnum[31]} - N; hnum <= {hnum[30:0], 1'b1};
                end else begin
                    hrem <= {hrem[6:0], hnum[31]}; hnum <= {hnum[30:0], 1'b0};
                end
                if (it == 6'd31) st <= S_SC; else it <= it + 1;
            end
            S_SC: begin
                Hq = hnum[24:0];
                score <= 32'd20 * BQ + 32'd35 * Cq + 32'd30 * Hq;
                sc60  <= 32'd20 * BQ + ((N < W60) ? 32'd0 : 32'd35 * Cq) + 32'd30 * Hq;
                st <= S_CHK;
            end
            S_CHK: begin
                alarm <= (warm ? sc60 : score) >= THR;
                kk <= kk + 1; done <= 1'b1; st <= S_IDLE;
                kk_c[chl] <= kk + 1; s1_c[chl] <= s1; s2_c[chl] <= s2; alt_c[chl] <= alt; ds_c[chl] <= dsum;
            end
            default: st <= S_IDLE;
        endcase
    end
endmodule
