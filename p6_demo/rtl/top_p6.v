// top_p6.v - Phase 6: one standalone demo design with the three board tests
//
//   test 2  = Phase 2  keyed set index vs akita (9,496 vectors)
//   test 4b = Phase 4b TLB + live re-key + FlushPID + real page walks on SDRAM (32,768 accesses)
//   test 5  = Phase 5  fused detector on chip (trimmed set: 13 traces, 3,164 decisions)
//
// Buttons
//   KEY0  start the selected test
//   KEY1  next test (2 -> 4b -> 5 -> 2); the HEX shows its name "P   2" / "P  4b" / "P   5" for 2 s
//   KEY2  hold: show the name of the selected test
//   KEY3  clear the selected test's results (Phase 2 and 4b; Phase 5 restarts on KEY0)
// Switches keep the meaning they had in each phase (see PHASE6_SUMMARY.md / DEMO_SCRIPT.md).
// HEX5..HEX0 and LEDR show the selected test exactly as its own phase did; LEDR7 = heartbeat.
// Every input from another clock (KEY, SW, JTAG sources) passes 2 flip-flops before use.
// JTAG In-System Sources & Probes: "P2" (new), "P4B" and "P5" (as in Phases 4b and 5), so a
// laptop script can run and read every test without touching the buttons.
`timescale 1ns/1ps
module top_p6 #(
    parameter DB_BITS   = 19,        // KEY debounce: 2^19 cycles = 10.5 ms
    parameter NAME_BITS = 27,        // name display time: 2^27 cycles = 2.7 s ... shown for 2^26..2^27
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
    // ---------------- clocks (as Phase 4b): logic clock + SDRAM clock 3 ns earlier ----------------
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

    // power-on reset for the detector core (after the PLL locks)
    reg [3:0] por = 0;
    wire rst = ~&por;
    always @(posedge clk) if (!locked) por <= 0; else if (rst) por <= por + 1'b1;

    // ---------------- synchronise KEY and SW (2 flops) ----------------
    reg [3:0] key_s1 = 4'hF, key_s2 = 4'hF;
    reg [9:0] sw_s1 = 0, sw_s2 = 0;
    always @(posedge clk) begin key_s1 <= KEY; key_s2 <= key_s1; sw_s1 <= SW; sw_s2 <= sw_s1; end

    // debounce KEY0 and KEY1 (press = falling edge of the stable level)
    reg [DB_BITS-1:0] db0 = 0, db1 = 0;
    reg k0_st = 1'b1, k0_pv = 1'b1, k1_st = 1'b1, k1_pv = 1'b1;
    always @(posedge clk) begin
        if (key_s2[0] == k0_st) db0 <= 0; else begin db0 <= db0 + 1'b1; if (&db0) k0_st <= key_s2[0]; end
        if (key_s2[1] == k1_st) db1 <= 0; else begin db1 <= db1 + 1'b1; if (&db1) k1_st <= key_s2[1]; end
        k0_pv <= k0_st; k1_pv <= k1_st;
    end
    wire k0_press = k0_pv & ~k0_st;
    wire k1_press = k1_pv & ~k1_st;
    wire k2_hold  = ~key_s2[2];
    wire k3_hold  = ~key_s2[3];

    // ---------------- test selection ----------------
    localparam T2 = 2'd0, T4B = 2'd1, T5 = 2'd2;
    reg [1:0] tsel = T2;
    reg [NAME_BITS-1:0] name_t = 0;                // name shown while name_t != 0
    always @(posedge clk) begin
        if (k1_press) begin
            tsel   <= (tsel == T5) ? T2 : tsel + 1'b1;
            name_t <= {NAME_BITS{1'b1}};
        end else if (name_t != 0) name_t <= name_t - 1'b1;
    end

    // ---------------- Phase 2 unit + its JTAG instance "P2" ----------------
    wire [3:0] src2;                               // [0] remote [1] start [2] fault [3] clear
    reg  [3:0] s2_1 = 0, s2_2 = 0, s2_3 = 0;
    always @(posedge clk) begin s2_1 <= src2; s2_2 <= s2_1; s2_3 <= s2_2; end
    wire p2_remote = s2_2[0];
    wire p2_start  = (k0_press & (tsel == T2)) | (p2_remote & s2_2[1] & ~s2_3[1]);
    wire p2_clear  = (k3_hold & (tsel == T2)) | (p2_remote & s2_2[3]);
    wire p2_fault  = p2_remote ? s2_2[2] : sw_s2[9];

    wire [23:0] v2;  wire [9:0] l2;  wire d2, ok2;
    wire [15:0] p2_err, p2_chk, p2_sig;  wire [31:0] p2_cyc;  wire [7:0] p2_fb;
    p2_unit u_p2 (.clk(clk), .start(p2_start), .clear(p2_clear), .fault_in(p2_fault), .dsel(sw_s2[1:0]),
                  .shown(v2), .leds(l2), .done(d2), .pass(ok2),
                  .errors(p2_err), .checked(p2_chk), .sig(p2_sig), .cycles(p2_cyc), .first_bad(p2_fb));
    reg [7:0] p2_runs = 0;  reg d2_d = 0;
    always @(posedge clk) begin d2_d <= d2; if (d2 && !d2_d) p2_runs <= p2_runs + 1'b1; end
    wire [99:0] probe2 = {p2_fault, ok2 ? 1'b0 : d2, ok2, d2, p2_runs, p2_fb, p2_cyc, p2_sig, p2_chk, p2_err};
`ifdef SIM
    assign src2 = 4'd0;
`else
    altsource_probe #(
        .sld_auto_instance_index("YES"), .sld_instance_index(0), .instance_id("P2"),
        .probe_width(100), .source_width(4), .source_initial_value("0"),
        .enable_metastability("NO")
    ) u_issp2 (.probe(probe2), .source(src2));
`endif

    // ---------------- Phase 4b unit ----------------
    wire [23:0] v4;  wire [9:0] l4;  wire d4, ok4;
    p4b_unit #(.INIT_WAIT(INIT_WAIT)) u_p4b (
        .clk(clk), .locked(locked), .key_start(k0_press & (tsel == T4B)), .key_clear(k3_hold & (tsel == T4B)),
        .sw(sw_s2), .shown(v4), .leds(l4), .done_o(d4), .pass_o(ok4),
        .DRAM_ADDR(DRAM_ADDR), .DRAM_BA(DRAM_BA), .DRAM_CAS_N(DRAM_CAS_N), .DRAM_RAS_N(DRAM_RAS_N),
        .DRAM_WE_N(DRAM_WE_N), .DRAM_CS_N(DRAM_CS_N), .DRAM_CKE(DRAM_CKE),
        .DRAM_LDQM(DRAM_LDQM), .DRAM_UDQM(DRAM_UDQM), .DRAM_DQ(DRAM_DQ));

    // ---------------- Phase 5 unit ----------------
    wire [23:0] v5;  wire [9:0] l5;  wire d5, ok5;
    p5_unit u_p5 (.clk(clk), .rst(rst), .key_start(k0_press & (tsel == T5)), .sw(sw_s2),
                  .shown(v5), .leds(l5), .done_o(d5), .pass_o(ok5));

    // ---------------- display ----------------
    wire show_name = k2_hold | (name_t != 0);
    reg [23:0] val;  reg [9:0] led;
    always @* case (tsel)
        T2:      begin val = v2; led = l2; end
        T4B:     begin val = v4; led = l4; end
        default: begin val = v5; led = l5; end
    endcase

    wire [6:0] d0, d1, d2s, d3, d4s, d5s;
    hex7seg h0 (.x(val[3:0]),   .seg(d0));
    hex7seg h1 (.x(val[7:4]),   .seg(d1));
    hex7seg h2 (.x(val[11:8]),  .seg(d2s));
    hex7seg h3 (.x(val[15:12]), .seg(d3));
    hex7seg h4 (.x(val[19:16]), .seg(d4s));
    hex7seg h5 (.x(val[23:20]), .seg(d5s));

    // names, active-low {g,f,e,d,c,b,a}: P = 0001100, blank = 1111111
    localparam [6:0] SP = 7'b0001100, SB = 7'b1111111, S2 = 7'b0100100, S4 = 7'b0011001,
                     Sb = 7'b0000011, S5 = 7'b0010010;
    wire [6:0] n1 = (tsel == T4B) ? S4 : SB;
    wire [6:0] n0 = (tsel == T2) ? S2 : (tsel == T4B) ? Sb : S5;
    assign HEX5 = show_name ? SP : d5s;
    assign HEX4 = show_name ? SB : d4s;
    assign HEX3 = show_name ? SB : d3;
    assign HEX2 = show_name ? SB : d2s;
    assign HEX1 = show_name ? n1 : d1;
    assign HEX0 = show_name ? n0 : d0;

    reg [25:0] hb = 0;
    always @(posedge clk) hb <= hb + 1'b1;
    assign LEDR = {led[9:8], hb[25], led[6:0]};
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
