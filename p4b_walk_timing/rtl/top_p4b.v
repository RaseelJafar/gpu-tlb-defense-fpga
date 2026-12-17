// top_p4b.v - Phase 4b / Test T6: page walks timed on real SDRAM
//
// Phase 4 (TLB + live re-key + FlushPID, checked against akita access by access)
// plus a real page-table walk on every TLB miss: the TLB STALLS while the
// walker reads 4 dependent page-table levels from the board's 64 MB SDRAM.
// Every time below is counted by the FPGA itself in 20 ns clock cycles.
//
// Controls (switches sampled when KEY0 is pressed)
//   KEY0  start      KEY1  clear results
//   SW6:4 rotation period: 0 off, 1 k=1, 2 k=2, 3 k=4, 4 k=8, 5 k=16
//   SW9   fault: re-key WITHOUT flush (TLB mismatches must appear)
//   SW7   fault: tenant-2 leaf entries written wrong (walk errors must appear)
//   SW8   SDRAM read capture one cycle later (board fallback, normally 0)
//   SW3:0 value on HEX5..HEX0 (24-bit hex):
//     0 TLB mismatches   1 hits        2 misses        3 victim misses
//     4 page walks       5 walk errors 6 avg walk cyc  7 min walk cyc
//     8 max walk cyc     9 run cycles  A walk cycles   B flush cycles
//     C re-keys          D flushed     E cross-tenant  F page-table init cycles
// LEDs: LEDR0 PASS, LEDR1 running, LEDR2 done, LEDR3 flushing, LEDR4 walking,
//       LEDR5 writing page tables, LEDR6 a fault switch on, LEDR7 heartbeat,
//       LEDR8 rotation on, LEDR9 FAIL
`timescale 1ns/1ps
module top_p4b #(
    parameter NA        = 32768,
    parameter NE        = 32,
    parameter SLICE_B   = 10,
    parameter DB_BITS   = 19,
    parameter INIT_WAIT = 10000      // SDRAM power-up wait (200 us)
) (
    input  wire        CLOCK_50,
    input  wire [3:0]  KEY,
    input  wire [9:0]  SW,
    output wire [9:0]  LEDR,
    output wire [6:0]  HEX0, HEX1, HEX2, HEX3, HEX4, HEX5,
    // SDRAM
    output wire [12:0] DRAM_ADDR,
    output wire [1:0]  DRAM_BA,
    output wire        DRAM_CAS_N, DRAM_RAS_N, DRAM_WE_N, DRAM_CS_N, DRAM_CKE, DRAM_CLK,
    output wire        DRAM_LDQM, DRAM_UDQM,
    inout  wire [15:0] DRAM_DQ
);
    localparam W = 27, AW = 15;

    // ---------------- clocks: logic clock + SDRAM clock 3 ns earlier ----------------
    wire clk, clk_sd, locked;
`ifdef SIM
    assign clk = CLOCK_50;
    reg clk_sd_r = 1'b0;
    always @(CLOCK_50) clk_sd_r <= #17 CLOCK_50;     // = 3 ns ahead of the next edge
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

    // ---------------- buttons ----------------
    reg [1:0] k0_s = 2'b11, k1_s = 2'b11;
    always @(posedge clk) begin k0_s <= {k0_s[0], KEY[0]}; k1_s <= {k1_s[0], KEY[1]}; end
    reg [DB_BITS-1:0] db_cnt = 0;
    reg k0_stable = 1'b1, k0_prev = 1'b1;
    always @(posedge clk) begin
        if (k0_s[1] == k0_stable) db_cnt <= 0;
        else begin db_cnt <= db_cnt + 1'b1; if (&db_cnt) k0_stable <= k0_s[1]; end
        k0_prev <= k0_stable;
    end
    // ---------------- JTAG remote control (In-System Sources & Probes) ----------------
    // A Tcl script on the laptop sets these sources and reads the probe bus, so the
    // results can be read over USB instead of from the HEX displays.
    //   src[0] remote (use src instead of switches)  src[1] start  src[2] clear
    //   src[5:3] rotation code  src[6] no-flush fault  src[7] bad-leaf fault  src[8] late capture
    wire [8:0] src;
    reg  [8:0] src_s1 = 0, src_s2 = 0, src_s3 = 0;
    always @(posedge clk) begin src_s1 <= src; src_s2 <= src_s1; src_s3 <= src_s2; end
    wire       remote   = src_s2[0];
    wire       r_start  = src_s2[1] & ~src_s3[1];
    wire [2:0] sel_mode = remote ? src_s2[5:3] : SW[6:4];
    wire       sel_nofl = remote ? src_s2[6]   : SW[9];
    wire       sel_bad  = remote ? src_s2[7]   : SW[7];
    wire       sel_late = remote ? src_s2[8]   : SW[8];

    wire start_pulse = ((k0_prev & ~k0_stable) | r_start) & locked;
    wire clear       = ~k1_s[1] | (remote & src_s2[2]);

    // ---------------- golden data (same as Phase 4) ----------------
    reg [63:0]    trom [0:NA-1];
    reg [8*W+7:0] krom [0:NE-1];
    initial begin
        $readmemh("vectors/rekey_trace.hex", trom);
        $readmemh("vectors/epoch_keys.hex",  krom);
    end

    // ---------------- SDRAM + walker ----------------
    reg         sample_late = 1'b0;
    wire        m_ready, m_req, m_we, m_done, sd_init_done;
    wire [24:0] m_addr;
    wire [31:0] m_wdata, m_rdata;
    wire [23:0] sd_refreshes;
    sdram_ctrl #(.INIT_WAIT(INIT_WAIT)) u_sd (
        .clk(clk), .sample_late(sample_late),
        .req(m_req), .we(m_we), .addr(m_addr), .wdata(m_wdata),
        .ready(m_ready), .done(m_done), .rdata(m_rdata), .init_done(sd_init_done), .refreshes(sd_refreshes),
        .sd_a(DRAM_ADDR), .sd_ba(DRAM_BA), .sd_cs_n(DRAM_CS_N), .sd_ras_n(DRAM_RAS_N),
        .sd_cas_n(DRAM_CAS_N), .sd_we_n(DRAM_WE_N), .sd_cke(DRAM_CKE), .sd_dqm({DRAM_UDQM, DRAM_LDQM}),
        .sd_dq(DRAM_DQ));

    // ---------------- control ----------------
    localparam S_IDLE = 5'd0, S_CLR = 5'd1, S_CLRW = 5'd2, S_CLRB = 5'd3, S_PTI = 5'd4, S_PTIW = 5'd5,
               S_CHK = 5'd6, S_FL = 5'd7, S_FLW = 5'd8, S_FETCH = 5'd9, S_KEY = 5'd10, S_IDX = 5'd11,
               S_REQ = 5'd12, S_WAIT = 5'd13, S_WALK = 5'd14, S_WALKW = 5'd15, S_DIV = 5'd16, S_DONE = 5'd17;
    reg [4:0]    state = S_IDLE;
    reg [AW-1:0] addr  = 0;
    reg [2:0]    mode  = 3'd0;
    reg [4:0]    kmask = 5'd0;
    reg          rot = 1'b0, fault = 1'b0, fault_leaf = 1'b0;
    reg [4:0]    epoch = 0;
    reg          pt_ok = 1'b0, pt_fault = 1'b0;   // page tables written, and with which fault setting

    reg  [63:0]    tw;   always @(posedge clk) tw <= trom[addr];
    wire [1:0]     pid = tw[63:62];
    wire [4:0]     kid = (pid == 2'd1) ? epoch : 5'd0;
    reg  [8*W+7:0] kw;   always @(posedge clk) kw <= krom[kid];
    wire [3:0]     exp_out = tw[61 - 4*mode -: 4];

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
    wire [3:0] got = {t_hit, t_sub, t_ev, t_cross};

    wire w_busy, w_init_done, w_done, w_err;
    pt_walker u_walk (.clk(clk), .init_start(state == S_PTI), .fault_leaf(fault_leaf),
                      .walk_start(state == S_WALK), .walk_pid(pid), .walk_vp(tw[30:0]),
                      .busy(w_busy), .init_done(w_init_done), .walk_done(w_done), .walk_err(w_err),
                      .m_ready(m_ready), .m_req(m_req), .m_we(m_we), .m_addr(m_addr), .m_wdata(m_wdata),
                      .m_done(m_done), .m_rdata(m_rdata));

    wire [AW-SLICE_B-1:0] round = addr[AW-1:SLICE_B];
    wire rekey_due = rot && addr != 0 && addr[SLICE_B-1:0] == 0 && (round[4:0] & kmask) == 0;

    // ---------------- counters ----------------
    reg [23:0] mism = 0, hits = 0, misses = 0, missv = 0, walks = 0, werr = 0,
               wmin = 24'hFFFFFF, wmax = 0, cycles = 0, wcyc = 0, flcyc = 0, rekeys = 0,
               flsum = 0, xevs = 0, initcyc = 0, wavg = 0;
    reg [15:0] wcur = 0;                         // cycles of the walk in progress

    // average = wcyc / walks, restoring division at the end of the run
    reg [23:0] dq_r = 0, dr = 0;
    reg [4:0]  dn = 0;
    wire [24:0] dsub = {dr, dq_r[23]} - {1'b0, walks};

    always @(posedge clk) begin
        if (clear) begin
            state <= S_IDLE; epoch <= 0;
            {mism, hits, misses, missv, walks, werr, wmax, cycles, wcyc, flcyc, rekeys, flsum, xevs, initcyc, wavg} <= 0;
            wmin <= 24'hFFFFFF;
        end else begin
            if (state >= S_CHK && state <= S_WALKW) cycles <= cycles + 1'b1;
            if (state == S_FL || state == S_FLW)    flcyc  <= flcyc + 1'b1;
            if (state == S_PTI || state == S_PTIW)  initcyc <= initcyc + 1'b1;
            case (state)
                S_IDLE, S_DONE: if (start_pulse) begin
                    case (sel_mode)
                        3'd1: begin mode <= 3'd1; kmask <= 5'd0;  rot <= 1'b1; end
                        3'd2: begin mode <= 3'd2; kmask <= 5'd1;  rot <= 1'b1; end
                        3'd3: begin mode <= 3'd3; kmask <= 5'd3;  rot <= 1'b1; end
                        3'd4: begin mode <= 3'd4; kmask <= 5'd7;  rot <= 1'b1; end
                        3'd5: begin mode <= 3'd5; kmask <= 5'd15; rot <= 1'b1; end
                        default: begin mode <= 3'd0; kmask <= 5'd0; rot <= 1'b0; end
                    endcase
                    fault <= sel_nofl; fault_leaf <= sel_bad; sample_late <= sel_late;
                    addr <= 0; epoch <= 0;
                    {mism, hits, misses, missv, walks, werr, wmax, cycles, wcyc, flcyc, rekeys, flsum, xevs, initcyc, wavg} <= 0;
                    wmin <= 24'hFFFFFF;
                    state <= S_CLR;
                end
                S_CLR:   state <= S_CLRW;
                S_CLRW:  state <= S_CLRB;
                S_CLRB:  if (!t_busy) state <= (pt_ok && pt_fault == fault_leaf) ? S_CHK : S_PTI;
                // page tables: written once, again only if SW7 changed
                S_PTI:   state <= S_PTIW;
                S_PTIW:  if (w_init_done) begin pt_ok <= 1'b1; pt_fault <= fault_leaf; state <= S_CHK; end
                S_CHK:   if (rekey_due) begin
                             epoch <= epoch + 1'b1; rekeys <= rekeys + 1'b1;
                             state <= fault ? S_FETCH : S_FL;
                         end else state <= S_FETCH;
                S_FL:    state <= S_FLW;
                S_FLW:   if (t_done) begin flsum <= flsum + t_flushed; state <= S_FETCH; end
                S_FETCH: state <= S_KEY;
                S_KEY:   state <= S_IDX;
                S_IDX:   state <= S_REQ;
                S_REQ:   state <= S_WAIT;
                S_WAIT:  if (t_done) begin
                    if (got != exp_out) mism <= mism + 1'b1;
                    if (t_cross) xevs <= xevs + 1'b1;
                    if (t_hit) begin
                        hits <= hits + 1'b1;
                        if (addr == NA-1) state <= S_DIV; else begin addr <= addr + 1'b1; state <= S_CHK; end
                    end else begin                        // miss: the TLB stalls for a page walk
                        misses <= misses + 1'b1;
                        if (pid == 2'd1) missv <= missv + 1'b1;
                        wcur <= 0;
                        state <= S_WALK;
                    end
                end
                S_WALK:  begin wcur <= wcur + 1'b1; state <= S_WALKW; end
                S_WALKW: begin
                    wcur <= wcur + 1'b1;
                    if (w_done) begin
                        walks <= walks + 1'b1;
                        if (w_err) werr <= werr + 1'b1;
                        wcyc <= wcyc + wcur + 1'b1;
                        if (wcur + 1'b1 < wmin) wmin <= wcur + 1'b1;
                        if (wcur + 1'b1 > wmax) wmax <= wcur + 1'b1;
                        if (addr == NA-1) state <= S_DIV; else begin addr <= addr + 1'b1; state <= S_CHK; end
                    end
                end
                S_DIV: begin                               // 24-step restoring division
                    if (dn == 0) begin dq_r <= wcyc; dr <= 0; dn <= 5'd1; end
                    else begin
                        if (!dsub[24]) begin dr <= dsub[23:0]; dq_r <= {dq_r[22:0], 1'b1}; end
                        else           begin dr <= {dr[22:0], dq_r[23]}; dq_r <= {dq_r[22:0], 1'b0}; end
                        if (dn == 5'd24) begin
                            wavg <= (walks == 0) ? 24'd0 : (!dsub[24] ? {dq_r[22:0], 1'b1} : {dq_r[22:0], 1'b0});
                            dn <= 0; state <= S_DONE;
                        end else dn <= dn + 1'b1;
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // ---------------- display ----------------
    reg [23:0] shown;
    always @* case (SW[3:0])
        4'h0: shown = mism;   4'h1: shown = hits;   4'h2: shown = misses; 4'h3: shown = missv;
        4'h4: shown = walks;  4'h5: shown = werr;   4'h6: shown = wavg;   4'h7: shown = (walks == 0) ? 24'd0 : wmin;
        4'h8: shown = wmax;   4'h9: shown = cycles; 4'hA: shown = wcyc;   4'hB: shown = flcyc;
        4'hC: shown = rekeys; 4'hD: shown = flsum;  4'hE: shown = xevs;   default: shown = initcyc;
    endcase
    hex7seg h0 (.x(shown[3:0]),   .seg(HEX0));
    hex7seg h1 (.x(shown[7:4]),   .seg(HEX1));
    hex7seg h2 (.x(shown[11:8]),  .seg(HEX2));
    hex7seg h3 (.x(shown[15:12]), .seg(HEX3));
    hex7seg h4 (.x(shown[19:16]), .seg(HEX4));
    hex7seg h5 (.x(shown[23:20]), .seg(HEX5));

    // probe bus for the JTAG readout (LSB first)
    reg  [7:0]   run_count = 0;
    reg          was_done = 1'b0;
    always @(posedge clk) begin
        was_done <= (state == S_DONE);
        if (state == S_DONE && !was_done) run_count <= run_count + 1'b1;
    end
    wire [399:0] probe = {mode, sd_init_done, pt_ok, (state == S_DONE) & ((mism != 0) | (werr != 0)),
                          (state == S_DONE) & (mism == 0) & (werr == 0), (state == S_DONE), run_count,
                          initcyc, xevs, flsum, rekeys, flcyc, wcyc, cycles, wmax, wmin, wavg,
                          werr, walks, missv, misses, hits, mism};
`ifdef SIM
    assign src = 9'd0;
`else
    altsource_probe #(
        .sld_auto_instance_index("YES"), .sld_instance_index(0), .instance_id("P4B"),
        .probe_width(400), .source_width(9), .source_initial_value("0"),
        .enable_metastability("NO")
    ) u_issp (.probe(probe), .source(src));
`endif

    reg [25:0] hb = 0;
    always @(posedge clk) hb <= hb + 1'b1;
    wire done = (state == S_DONE);
    assign LEDR[0] = done & (mism == 0) & (werr == 0);
    assign LEDR[1] = ~done & (state != S_IDLE);
    assign LEDR[2] = done;
    assign LEDR[3] = (state == S_FL) | (state == S_FLW);
    assign LEDR[4] = (state == S_WALK) | (state == S_WALKW);
    assign LEDR[5] = (state == S_PTI) | (state == S_PTIW);
    assign LEDR[6] = fault | fault_leaf;
    assign LEDR[7] = hb[25];
    assign LEDR[8] = rot;
    assign LEDR[9] = done & ((mism != 0) | (werr != 0));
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
