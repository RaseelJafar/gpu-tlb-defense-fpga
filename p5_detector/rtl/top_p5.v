// top_p5.v - Phase 5 on the DE1-SoC: the fused detector replayed on the Phase Two traces.
// KEY0 = run all 168 runs (42 traces x raw/steered x A=0/1, 10,276 round prefixes)
// SW3:0 = counter shown on HEX5..HEX0     SW7 = no mean removal   SW8 = honeypot off
// SW9 = wrong slice period (19)          (SW7-9 are negative controls, latched at KEY0)
// LEDR0 pass, 1 running, 2 done, 3 last alarm, 4 DFT busy, 5 dividing, 6 fault on,
//      7 heartbeat, 8 attack-class trace running, 9 fail
// In-System Sources & Probes instance "P5" lets a host script run every test and read
// every counter and every per-run record over the USB-Blaster (JTAG).
module top_p5 (
    input  wire       CLOCK_50,
    input  wire [3:0] KEY,
    input  wire [9:0] SW,
    output wire [9:0] LEDR,
    output wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5
);
    wire clk = CLOCK_50;
    reg [3:0] por = 0;
    wire rst = ~&por;
    always @(posedge clk) if (rst) por <= por + 1;

    reg [9:0] sw_s, sw_ss; reg k0_s, k0_ss, k0_d;
    always @(posedge clk) begin sw_s <= SW; sw_ss <= sw_s; k0_s <= KEY[0]; k0_ss <= k0_s; k0_d <= k0_ss; end
    wire key_start = k0_d & ~k0_ss;                    // press (active low)

    // ---- JTAG sources / probes ----
    wire [13:0]  src;
    wire [468:0] probe;
    // src comes from the JTAG clock domain: synchronise it (2 flops) before any use,
    // otherwise one start pulse can reach some registers and miss others.
    reg  [13:0] src_s1 = 0, src_s2 = 0;
    reg  s1_d = 0;
    always @(posedge clk) begin src_s1 <= src; src_s2 <= src_s1; s1_d <= src_s2[1]; end
    wire remote = src_s2[0];
    wire start  = key_start | (remote & src_s2[1] & ~s1_d);
    wire [2:0] faults = remote ? src_s2[13:11] : {sw_ss[9], sw_ss[8], sw_ss[7]};   // {period19, hpoff, nomean}

    wire [52:0] rrec;
    wire busy, done, la, idft, idiv, atk;
    wire [31:0] c0, c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12, c13, c14, c15;
    p5_core core (
        .clk(clk), .rst(rst), .start(start),
        .f_period19(faults[2]), .f_hpoff(faults[1]), .f_nomean(faults[0]),
        .rsel(src_s2[10:3]), .rrec(rrec), .busy(busy), .done(done), .last_alarm(la),
        .in_dft(idft), .in_div(idiv), .atk_run(atk),
        .c_pref(c0), .c_smis(c1), .c_amis(c2), .c_runs(c3), .c_benf(c4), .c_atkf(c5), .c_afif(c6),
        .c_benany(c7), .c_ben60(c8), .c_atklat(c9), .c_afilat(c10), .c_bins(c11),
        .c_cyc(c12), .c_dmax(c13), .c_davg(c14), .c_sig(c15));

    reg [2:0] flt_run = 0;  reg [7:0] run_count = 0;  reg done_d = 0;
    always @(posedge clk) begin
        done_d <= done;
        if (start && !busy) flt_run <= faults;
        if (done && !done_d) run_count <= run_count + 1;
    end
    wire pass = done && flt_run == 3'd0 && c0 == 32'd10276 && c1 == 0 && c2 == 0 && c15 == 32'h947396F4;
    wire fail = done && !pass;

    assign probe = { run_count, la, flt_run, busy, fail, pass, done,          // [468:457]
                     rrec,                                                    // [456:404]
                     c15, c12,                                                // [403:340] sig, cycles (32 bit)
                     c14[23:0], c13[23:0], c11[23:0], c10[23:0], c9[23:0], c8[23:0], c7[23:0],
                     c6[23:0], c5[23:0], c4[23:0], c3[23:0], c2[23:0], c1[23:0], c0[23:0] };   // [335:0]
    altsource_probe #(
        .sld_auto_instance_index("YES"), .sld_instance_index(0), .instance_id("P5"),
        .probe_width(469), .source_width(14), .source_initial_value("0"),
        .enable_metastability("NO")
    ) u_issp (.probe(probe), .source(src));

    // ---- display ----
    reg [31:0] shown;
    always @(*) case (sw_ss[3:0])
        4'h0: shown = c0;  4'h1: shown = c1;  4'h2: shown = c2;  4'h3: shown = c3;
        4'h4: shown = c4;  4'h5: shown = c5;  4'h6: shown = c6;  4'h7: shown = c7;
        4'h8: shown = c8;  4'h9: shown = c9;  4'hA: shown = c10; 4'hB: shown = c11;
        4'hC: shown = c12; 4'hD: shown = c13; 4'hE: shown = c14; default: shown = c15;
    endcase
    hex7seg h0 (.x(shown[3:0]),   .seg(HEX0));
    hex7seg h1 (.x(shown[7:4]),   .seg(HEX1));
    hex7seg h2 (.x(shown[11:8]),  .seg(HEX2));
    hex7seg h3 (.x(shown[15:12]), .seg(HEX3));
    hex7seg h4 (.x(shown[19:16]), .seg(HEX4));
    hex7seg h5 (.x(shown[23:20]), .seg(HEX5));

    reg [25:0] hb; always @(posedge clk) hb <= hb + 1;
    assign LEDR = { fail, atk, hb[25], (faults != 3'd0), idiv, idft, la, done, busy, pass };
endmodule

// active-low 7-segment decoder, segment order {g,f,e,d,c,b,a}
module hex7seg (input wire [3:0] x, output reg [6:0] seg);
    always @(*) case (x)
        4'h0: seg = 7'b1000000; 4'h1: seg = 7'b1111001; 4'h2: seg = 7'b0100100; 4'h3: seg = 7'b0110000;
        4'h4: seg = 7'b0011001; 4'h5: seg = 7'b0010010; 4'h6: seg = 7'b0000010; 4'h7: seg = 7'b1111000;
        4'h8: seg = 7'b0000000; 4'h9: seg = 7'b0010000; 4'hA: seg = 7'b0001000; 4'hB: seg = 7'b0000011;
        4'hC: seg = 7'b1000110; 4'hD: seg = 7'b0100001; 4'hE: seg = 7'b0000110; default: seg = 7'b0001110;
    endcase
endmodule
