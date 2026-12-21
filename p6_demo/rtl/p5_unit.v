// p5_unit.v - Phase 6: the Phase 5 detector test as a unit, on the TRIMMED trace set
// (13 traces x raw/steered x A = 0/1 = 52 runs, 3,164 round decisions; list in
// tools/pack_p6_p5.py). Same p5_core, same controls and same JTAG instance "P5" as
// p5_detector/rtl/top_p5.v; the buttons, HEX and LED drivers moved to top_p6.v.
//   SW3:0 counter shown, SW4 alarm rule (0 = PoC, 1 = 60-round warm-up),
//   SW7 no mean removal, SW8 honeypot off, SW9 slice period 19 (latched at KEY0)
// PASS = done, no fault switch, 3,164 decisions, 0 score and 0 alarm differences,
// signature CAA98302 (the score signature of the trimmed set; it does not depend on SW4).
`timescale 1ns/1ps
module p5_unit #(
    parameter NTR   = 13,
    parameter NTROM = 35840,
    parameter NTW   = 3212,
    parameter NBQ   = 1582,
    parameter NGOLD = 3164,
    parameter [31:0] SIG_OK = 32'hCAA98302
) (
    input  wire        clk,
    input  wire        rst,
    input  wire        key_start,    // one-cycle pulse (KEY0 while this test is selected)
    input  wire [9:0]  sw,           // synchronised switches
    output reg  [23:0] shown,
    output wire [9:0]  leds,
    output wire        done_o,
    output wire        pass_o
);
    localparam NRUN = 4*NTR;

    // ---- JTAG sources / probes (instance "P5", same layout as Phase 5) ----
    wire [14:0]  src;
    wire [469:0] probe;
    reg  [14:0] src_s1 = 0, src_s2 = 0;
    reg  s1_d = 0;
    always @(posedge clk) begin src_s1 <= src; src_s2 <= src_s1; s1_d <= src_s2[1]; end
    wire remote = src_s2[0];
    wire start  = key_start | (remote & src_s2[1] & ~s1_d);
    wire [2:0] faults = remote ? src_s2[13:11] : {sw[9], sw[8], sw[7]};   // {period19, hpoff, nomean}
    wire       warm   = remote ? src_s2[14] : sw[4];

    wire [52:0] rrec;
    wire busy, done, la, idft, idiv, atk;
    wire [31:0] c0, c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15;
    p5_core #(.NTR(NTR), .NRUN(NRUN), .NTROM(NTROM), .NTW(NTW), .NBQ(NBQ), .NGOLD(NGOLD)) core (
        .clk(clk), .rst(rst), .start(start),
        .f_period19(faults[2]), .f_hpoff(faults[1]), .f_nomean(faults[0]), .warm(warm),
        .rsel(src_s2[10:3]), .rrec(rrec), .busy(busy), .done(done), .last_alarm(la),
        .in_dft(idft), .in_div(idiv), .atk_run(atk),
        .c_pref(c0), .c_smis(c1), .c_amis(c2), .c_runs(c3), .c_benf(c4), .c_atkf(c5), .c_afif(c6),
        .c_benany(c7), .c_ben60(c8), .c_atklat(c9), .c_afilat(c10), .c_bins(c11),
        .c_cyc(c12), .c_dmax(c13), .c_davg(c14), .c_sig(c15));

    reg [2:0] flt_run = 0;  reg [7:0] run_count = 0;  reg done_d = 0;  reg warm_run = 0;
    always @(posedge clk) begin
        done_d <= done;
        if (start && !busy) begin flt_run <= faults; warm_run <= warm; end
        if (done && !done_d) run_count <= run_count + 1;
    end
    wire pass = done && flt_run == 3'd0 && c0 == NGOLD && c1 == 0 && c2 == 0 && c15 == SIG_OK;
    wire fail = done && !pass;
    assign done_o = done;
    assign pass_o = pass;

    assign probe = { warm_run,
                     run_count, la, flt_run, busy, fail, pass, done,
                     rrec,
                     c15, c12,
                     c14[23:0], c13[23:0], c11[23:0], c10[23:0], c9[23:0], c8[23:0], c7[23:0],
                     c6[23:0], c5[23:0], c4[23:0], c3[23:0], c2[23:0], c1[23:0], c0[23:0] };
`ifdef SIM
    assign src = 15'd0;
`else
    altsource_probe #(
        .sld_auto_instance_index("YES"), .sld_instance_index(0), .instance_id("P5"),
        .probe_width(470), .source_width(15), .source_initial_value("0"),
        .enable_metastability("NO")
    ) u_issp (.probe(probe), .source(src));
`endif

    always @(*) case (sw[3:0])
        4'h0: shown = c0[23:0];  4'h1: shown = c1[23:0];  4'h2: shown = c2[23:0];  4'h3: shown = c3[23:0];
        4'h4: shown = c4[23:0];  4'h5: shown = c5[23:0];  4'h6: shown = c6[23:0];  4'h7: shown = c7[23:0];
        4'h8: shown = c8[23:0];  4'h9: shown = c9[23:0];  4'hA: shown = c10[23:0]; 4'hB: shown = c11[23:0];
        4'hC: shown = c12[23:0]; 4'hD: shown = c13[23:0]; 4'hE: shown = c14[23:0]; default: shown = c15[23:0];
    endcase

    // LEDR as in Phase 5 (R7 heartbeat is added in the top)
    assign leds = { fail, atk, 1'b0, (faults != 3'd0), idiv, idft, la, done, busy, pass };
endmodule
