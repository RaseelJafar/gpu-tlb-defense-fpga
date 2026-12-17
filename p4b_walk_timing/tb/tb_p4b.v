// tb_p4b.v - T6 in simulation: TLB + re-key + flush + real page walks over an SDRAM model.
// Pin delays model the board: SDRAM clock and commands arrive 4 ns late, read data 1 ns late.
`timescale 1ns/1ps
module tb_p4b;
    reg        clk = 0;  always #10 clk = ~clk;          // 50 MHz
    reg  [3:0] KEY = 4'hF;
    reg  [9:0] SW  = 10'h000;
    wire [9:0] LEDR;
    wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    wire [12:0] A;  wire [1:0] BA;  wire CAS_N, RAS_N, WE_N, CS_N, CKE, DCLK, LDQM, UDQM;
    wire [15:0] DQ;

    top_p4b #(.DB_BITS(4), .INIT_WAIT(100)) dut (.CLOCK_50(clk), .KEY(KEY), .SW(SW), .LEDR(LEDR),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5),
        .DRAM_ADDR(A), .DRAM_BA(BA), .DRAM_CAS_N(CAS_N), .DRAM_RAS_N(RAS_N), .DRAM_WE_N(WE_N),
        .DRAM_CS_N(CS_N), .DRAM_CKE(CKE), .DRAM_CLK(DCLK), .DRAM_LDQM(LDQM), .DRAM_UDQM(UDQM), .DRAM_DQ(DQ));

    // board delays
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

    // akita totals per k (rekey_totals.csv)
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

    task press(input integer b);
        begin KEY[b] = 1'b0; repeat (60) @(posedge clk); KEY[b] = 1'b1; repeat (60) @(posedge clk); end
    endtask

    reg [23:0] v [0:15];
    integer fails = 0, n;
    task run(input integer md, input nofl, input badleaf);
        begin
            SW[6:4] = md; SW[9] = nofl; SW[7] = badleaf; SW[8] = 1'b0; repeat (5) @(posedge clk);
            press(1); press(0);
            wait (LEDR[2] === 1'b1); repeat (3) @(posedge clk);
            for (n = 0; n < 16; n = n + 1) begin SW[3:0] = n; #1; v[n] = hex6(0); end
            SW[3:0] = 0;
            $display("  k=%2d%s%s: mism=%0d hits=%0d misses=%0d walks=%0d walkErr=%0d walk avg/min/max=%0d/%0d/%0d cyc  run=%0d cyc  walkTotal=%0d  flush=%0d  rekeys=%0d flushed=%0d cross=%0d  ptInit=%0d",
                gk[md], nofl ? " NO-FLUSH" : "", badleaf ? " BAD-LEAF" : "",
                v[0], v[1], v[2], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11], v[12], v[13], v[14], v[15]);
            $fflush;
            if (!nofl && !badleaf) begin
                if (v[0] != 0 || v[5] != 0 || v[1] != gh[md] || v[2] != gm[md] || v[3] != gv[md] ||
                    v[4] != gm[md] || v[13] != gf[md] || v[12] != gr[md] || v[14] != gc[md]) begin
                    fails = fails + 1;
                    $display("    EXPECTED hits=%0d misses=%0d victimMiss=%0d flushed=%0d rekeys=%0d cross=%0d", gh[md], gm[md], gv[md], gf[md], gr[md], gc[md]);
                end
            end else if (nofl && v[0] == 0) fails = fails + 1;
            else if (badleaf && v[5] == 0) fails = fails + 1;
        end
    endtask

    // progress monitor
    integer cyc = 0;
    always @(posedge clk) begin
        cyc = cyc + 1;
        if (cyc % 500000 == 0) begin
            $display("    [%0d k cycles] state=%0d addr=%0d walks=%0d walkErr=%0d ptInit=%0d sdram writes=%0d reads=%0d viol=%0d",
                     cyc/1000, dut.state, dut.addr, dut.walks, dut.werr, dut.initcyc, mem.writes, mem.reads, mem.violations);
            $fflush;
        end
    end

    initial begin
        repeat (500) @(posedge clk);
        $display("T6-sim: TLB + re-key + flush + page walks on SDRAM, 32768 accesses");
        run(0, 0, 0);      // also writes the page tables
        run(5, 0, 0);      // k = 16
        run(3, 0, 0);      // k = 4
        run(1, 0, 0);      // k = 1
        run(5, 1, 0);      // k = 16 without flush
        run(0, 0, 1);      // wrong tenant-2 leaves (page tables rewritten)
        $display("  SDRAM model: %0d ACT, %0d reads, %0d writes, %0d refreshes, %0d timing violations",
                 mem.acts, mem.reads, mem.writes, mem.refreshes, mem.violations);
        if (mem.violations != 0) fails = fails + 1;
        $display("T6-sim: %s", fails == 0 ? "PASS" : "FAIL");
        $finish;
    end
endmodule
