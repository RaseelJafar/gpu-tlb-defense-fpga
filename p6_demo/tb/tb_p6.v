// tb_p6.v - Phase 6 in simulation: the merged design runs each test through its buttons and
// switches, and the values are read from the HEX displays, as a person would on the board.
// Plusargs choose the tests: +t2 +t4b +t5 (all three if none is given).
`timescale 1ns/1ps
module tb_p6;
    reg        clk = 0;  always #10 clk = ~clk;
    reg  [3:0] KEY = 4'hF;
    reg  [9:0] SW  = 10'h000;
    wire [9:0] LEDR;
    wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    wire [12:0] A;  wire [1:0] BA;  wire CAS_N, RAS_N, WE_N, CS_N, CKE, DCLK, LDQM, UDQM;
    wire [15:0] DQ;

    top_p6 #(.DB_BITS(4), .NAME_BITS(10), .INIT_WAIT(100)) dut (
        .CLOCK_50(clk), .KEY(KEY), .SW(SW), .LEDR(LEDR),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5),
        .DRAM_ADDR(A), .DRAM_BA(BA), .DRAM_CAS_N(CAS_N), .DRAM_RAS_N(RAS_N), .DRAM_WE_N(WE_N),
        .DRAM_CS_N(CS_N), .DRAM_CKE(CKE), .DRAM_CLK(DCLK), .DRAM_LDQM(LDQM), .DRAM_UDQM(UDQM), .DRAM_DQ(DQ));

    // board delays (as tb_p4b.v)
    wire        m_clk;    assign #4 m_clk = DCLK;
    wire [3:0]  m_cmd;    assign #4 m_cmd = {CS_N, RAS_N, CAS_N, WE_N};
    wire [1:0]  m_ba;     assign #4 m_ba  = BA;
    wire [12:0] m_a;      assign #4 m_a   = A;
    wire [15:0] m_dqin;   assign #4 m_dqin = DQ;
    wire [15:0] m_dqout;
    assign #1 DQ = m_dqout;
    sdram_model mem (.clk(m_clk), .cs_n(m_cmd[3]), .ras_n(m_cmd[2]), .cas_n(m_cmd[1]), .we_n(m_cmd[0]),
                     .ba(m_ba), .a(m_a), .dq_in(m_dqin), .dq_out(m_dqout));

    function [3:0] seg2hex(input [6:0] s);
        case (s)
            7'b1000000: seg2hex = 4'h0; 7'b1111001: seg2hex = 4'h1; 7'b0100100: seg2hex = 4'h2;
            7'b0110000: seg2hex = 4'h3; 7'b0011001: seg2hex = 4'h4; 7'b0010010: seg2hex = 4'h5;
            7'b0000010: seg2hex = 4'h6; 7'b1111000: seg2hex = 4'h7; 7'b0000000: seg2hex = 4'h8;
            7'b0010000: seg2hex = 4'h9; 7'b0001000: seg2hex = 4'hA; 7'b0000011: seg2hex = 4'hB;
            7'b1000110: seg2hex = 4'hC; 7'b0100001: seg2hex = 4'hD; 7'b0000110: seg2hex = 4'hE;
            default:    seg2hex = 4'hF;
        endcase
    endfunction
    function [23:0] hex6(input dummy);
        hex6 = {seg2hex(HEX5), seg2hex(HEX4), seg2hex(HEX3), seg2hex(HEX2), seg2hex(HEX1), seg2hex(HEX0)};
    endfunction

    task press(input integer b);
        begin KEY[b] = 1'b0; repeat (60) @(posedge clk); KEY[b] = 1'b1; repeat (60) @(posedge clk); end
    endtask
    // select a test with KEY1 and check the name on the HEX
    task select(input [1:0] t, input [13:0] name);   // name = {HEX1, HEX0} segments
        begin
            if (dut.tsel == t) KEY[2] = 1'b0;          // already selected: hold KEY2 to see the name
            while (dut.tsel != t) press(1);
            repeat (10) @(posedge clk);
            if (HEX5 !== 7'b0001100 || {HEX1, HEX0} !== name) begin fails = fails + 1; $display("  NAME WRONG for test %0d", t); end
            else $display("  KEY1 -> test %0d, name shown on HEX", t);
            KEY[2] = 1'b1;
            repeat (1100) @(posedge clk);             // let the name time out
        end
    endtask

    integer fails = 0, n;
    reg [23:0] v [0:15];
    task readall(input integer cnt);
        begin for (n = 0; n < cnt; n = n + 1) begin SW[3:0] = n; repeat (4) @(posedge clk); v[n] = hex6(0); end SW[3:0] = 0; end
    endtask
    task waitdone;  begin wait (LEDR[2] === 1'b1); repeat (5) @(posedge clk); end endtask
    task chk(input [255:0] what, input [23:0] got, input [23:0] want);
        begin
            if (got !== want) begin fails = fails + 1; $display("    %0s = %h  EXPECTED %h  <-- FAIL", what, got, want); end
            else $display("    %0s = %h ok", what, got);
        end
    endtask

    // ---------------- expected values ----------------
    integer gk[0:5], gh[0:5], gm[0:5], gv[0:5], go[0:5], ge[0:5], gc[0:5], gf[0:5], gr[0:5];
    integer fd, m, rc;
    reg [8*200-1:0] line;
    initial begin
        fd = $fopen("vectors/rekey_totals.csv", "r");
        rc = $fgets(line, fd);
        for (m = 0; m < 6; m = m + 1)
            rc = $fscanf(fd, "%d,%d,%d,%d,%d,%d,%d,%d,%d\n", gk[m], gh[m], gm[m], gv[m], go[m], ge[m], gc[m], gf[m], gr[m]);
        $fclose(fd);
    end

    task test2;
        begin
            $display("TEST 2 (keyed index, 9,496 vectors)");
            select(2'd0, {7'b1111111, 7'b0100100});
            SW = 0; press(0); waitdone;
            for (n = 0; n < 4; n = n + 1) begin SW[1:0] = n; repeat (4) @(posedge clk); v[n] = hex6(0); end
            chk("errors   (SW1:0=0)", v[0], 24'hFF0000); chk("checked  (SW1:0=1)", v[1], 24'hFF2518);
            chk("cycles   (SW1:0=2)", v[2], 24'hFF251D); chk("signature(SW1:0=3)", v[3], 24'hFF4F6B);
            if (LEDR[0] !== 1'b1) begin fails = fails + 1; $display("    LEDR0 not on"); end
            SW = 10'h200; press(0); waitdone;        // SW9 fault
            for (n = 0; n < 4; n = n + 1) begin SW[1:0] = n; repeat (4) @(posedge clk); v[n] = hex6(0); end
            chk("SW9 errors", v[0][15:0], 16'h0992); chk("SW9 signature", v[3][15:0], 16'hF438);
            if (LEDR[9] !== 1'b1) begin fails = fails + 1; $display("    LEDR9 not on with SW9"); end
            SW = 0;
        end
    endtask

    task run4b(input integer md, input nofl);
        begin
            SW = 0; SW[6:4] = md; SW[9] = nofl; repeat (5) @(posedge clk);
            press(3); press(0); waitdone; readall(16);
            $display("  k=%0d%s: mism=%0d hits=%0d misses=%0d victimMiss=%0d walks=%0d walkErr=%0d avg/min/max=%0d/%0d/%0d run=%0d flushCyc=%0d rekeys=%0d flushed=%0d cross=%0d ptInit=%0d",
                     gk[md], nofl ? " NO-FLUSH" : "", v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[11], v[12], v[13], v[14], v[15]);
            if (!nofl) begin
                if (v[0] != 0 || v[5] != 0 || v[1] != gh[md] || v[2] != gm[md] || v[3] != gv[md] || v[4] != gm[md] ||
                    v[13] != gf[md] || v[12] != gr[md] || v[14] != gc[md] || LEDR[0] !== 1'b1) begin
                    fails = fails + 1; $display("    FAIL: akita hits=%0d misses=%0d victim=%0d flushed=%0d rekeys=%0d cross=%0d", gh[md], gm[md], gv[md], gf[md], gr[md], gc[md]);
                end else $display("    = akita (hits, misses, victim misses, flushed, re-keys, cross-tenant), LEDR0 PASS");
            end else if (v[0] == 0 || LEDR[9] !== 1'b1) begin fails = fails + 1; $display("    FAIL: no-flush fault not caught"); end
            else $display("    no-flush fault caught (%0d mismatches), LEDR9 FAIL as expected", v[0]);
        end
    endtask
    task test4b;
        begin
            $display("TEST 4b (TLB + re-key + flush + page walks on SDRAM, 32,768 accesses)");
            select(2'd1, {7'b0011001, 7'b0000011});
            run4b(0, 0);      // off (also writes the page tables)
            run4b(5, 0);      // k = 16
            run4b(1, 0);      // k = 1 (every round)
            run4b(5, 1);      // k = 16, no flush (negative control)
            $display("  SDRAM model: %0d timing violations", mem.violations);
            if (mem.violations != 0) fails = fails + 1;
        end
    endtask

    // Phase 5 expected values (trimmed set) from rom/expected.json, written by tools/pack_p6_p5.py
    task run5(input [255:0] lab, input [9:0] sw, input [23:0] e0, e1, e2, e3, e4, e5, e6, e7, e8, e9, e10, e11, e15, input pass_exp);
        begin
            SW = sw; press(0); waitdone; readall(16);
            $display("  %0s", lab);
            chk("decisions", v[0], e0); chk("score mism", v[1], e1); chk("alarm mism", v[2], e2);
            chk("runs", v[3], e3); chk("benign final", v[4], e4); chk("attack final", v[5], e5);
            chk("fill final", v[6], e6); chk("benign any", v[7], e7); chk("benign any60", v[8], e8);
            chk("attack lat", v[9], e9); chk("fill lat", v[10], e10); chk("bins", v[11], e11);
            chk("signature", v[15], e15);
            $display("    cycles=%0d  max decision=%0d  avg decision=%0d", v[12], v[13], v[14]);
            if (LEDR[0] !== pass_exp) begin fails = fails + 1; $display("    LEDR0 = %b, expected %b", LEDR[0], pass_exp); end
        end
    endtask

    initial begin
        repeat (300) @(posedge clk);
        if ($test$plusargs("t2")  || !($test$plusargs("t4b") || $test$plusargs("t5"))) test2;
        if ($test$plusargs("t4b") || !($test$plusargs("t2")  || $test$plusargs("t5"))) test4b;
        if ($test$plusargs("t5")  || !($test$plusargs("t2")  || $test$plusargs("t4b"))) begin
            $display("TEST 5 (fused detector, trimmed set: 52 runs, 3,164 decisions)");
            select(2'd2, {7'b1111111, 7'b0010010});
            `include "tb/p5_expect.vh"
        end
        $display("T-P6 sim: %s (%0d failures)", fails == 0 ? "PASS" : "FAIL", fails);
        $finish;
    end
endmodule
