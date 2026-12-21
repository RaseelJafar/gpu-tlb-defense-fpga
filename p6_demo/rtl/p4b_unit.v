// p4b_unit.v - Phase 6: the Phase 4b test (TLB + live re-key + FlushPID + real page walks
// on the board SDRAM, checked against akita access by access) as a unit.
// The datapath, state machine, counters and the JTAG instance "P4B" are the Phase 4b ones
// (p4b_walk_timing/rtl/top_p4b.v). Changes for Phase 6:
//   * the PLL, buttons, HEX and LED drivers moved to top_p6.v;
//   * the trace ROM is 50 bits wide instead of 64, so the same 32,768 accesses fit next to
//     Phases 2 and 5 (same data, same order; tools/pack_p6_4b.py checks the round trip):
//       [49] tenant (0 = PID 1, 1 = PID 2)  [48:31] akita outcome per k mode, 3-bit code
//       [30:0] VA[46:16] (region + 64 KB sub-entry). Bits 37:31 of the Phase 4b word were
//       always 0, and the 4-bit outcome {hit, subfill, evict, cross} only takes 5 values:
//       0 = 0000 (fill, no eviction), 1 = 1000 hit, 2 = 0100 sub-fill, 3 = 0010 eviction,
//       4 = 0011 cross-tenant eviction.
// Display value (24 bit) chosen by SW3:0 exactly as in Phase 4b.
`timescale 1ns/1ps
module p4b_unit #(
    parameter NA        = 32768,
    parameter NE        = 32,
    parameter SLICE_B   = 10,
    parameter INIT_WAIT = 10000
) (
    input  wire        clk,
    input  wire        locked,
    input  wire        key_start,    // one-cycle pulse (KEY0 while this test is selected)
    input  wire        key_clear,    // level (KEY3 while this test is selected)
    input  wire [9:0]  sw,           // synchronised switches
    output reg  [23:0] shown,
    output wire [9:0]  leds,
    output wire        done_o,
    output wire        pass_o,
    // SDRAM
    output wire [12:0] DRAM_ADDR,
    output wire [1:0]  DRAM_BA,
    output wire        DRAM_CAS_N, DRAM_RAS_N, DRAM_WE_N, DRAM_CS_N, DRAM_CKE,
    output wire        DRAM_LDQM, DRAM_UDQM,
    inout  wire [15:0] DRAM_DQ
);
    localparam W = 27, AW = 15;

    // ---------------- JTAG remote control (In-System Sources & Probes "P4B", as Phase 4b) ----------------
    wire [8:0] src;
    reg  [8:0] src_s1 = 0, src_s2 = 0, src_s3 = 0;
    always @(posedge clk) begin src_s1 <= src; src_s2 <= src_s1; src_s3 <= src_s2; end
    wire       remote   = src_s2[0];
    wire       r_start  = src_s2[1] & ~src_s3[1];
    wire [2:0] sel_mode = remote ? src_s2[5:3] : sw[6:4];
    wire       sel_nofl = remote ? src_s2[6]   : sw[9];
    wire       sel_bad  = remote ? src_s2[7]   : sw[7];
    wire       sel_late = remote ? src_s2[8]   : sw[8];

    wire start_pulse = (key_start | r_start) & locked;
    wire clear       = key_clear | (remote & src_s2[2]);

    // ---------------- golden data (same as Phase 4) ----------------
    reg [49:0]    trom [0:NA-1];
    reg [8*W+7:0] krom [0:NE-1];
    initial begin
        $readmemh("vectors/rekey_trace50.hex", trom);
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

    reg  [49:0]    tw;   always @(posedge clk) tw <= trom[addr];
    wire [1:0]     pid = tw[49] ? 2'd2 : 2'd1;
    wire [4:0]     kid = (pid == 2'd1) ? epoch : 5'd0;
    reg  [8*W+7:0] kw;   always @(posedge clk) kw <= krom[kid];
    wire [2:0]     ecode = tw[48 - 3*mode -: 3];
    wire [3:0]     exp_out = (ecode == 3'd1) ? 4'b1000 : (ecode == 3'd2) ? 4'b0100 :
                             (ecode == 3'd3) ? 4'b0010 : (ecode == 3'd4) ? 4'b0011 : 4'b0000;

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

    // ---------------- display value (as Phase 4b) ----------------
    always @* case (sw[3:0])
        4'h0: shown = mism;   4'h1: shown = hits;   4'h2: shown = misses; 4'h3: shown = missv;
        4'h4: shown = walks;  4'h5: shown = werr;   4'h6: shown = wavg;   4'h7: shown = (walks == 0) ? 24'd0 : wmin;
        4'h8: shown = wmax;   4'h9: shown = cycles; 4'hA: shown = wcyc;   4'hB: shown = flcyc;
        4'hC: shown = rekeys; 4'hD: shown = flsum;  4'hE: shown = xevs;   default: shown = initcyc;
    endcase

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

    wire done = (state == S_DONE);
    assign done_o = done;
    assign pass_o = done & (mism == 0) & (werr == 0);
    // LEDR as in Phase 4b (R7 heartbeat is added in the top)
    assign leds = {done & ((mism != 0) | (werr != 0)), rot, 1'b0, fault | fault_leaf,
                   (state == S_PTI) | (state == S_PTIW), (state == S_WALK) | (state == S_WALKW),
                   (state == S_FL) | (state == S_FLW), done, ~done & (state != S_IDLE),
                   done & (mism == 0) & (werr == 0)};
endmodule
