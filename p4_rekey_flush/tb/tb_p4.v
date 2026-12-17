// tb_p4.v - T5 in simulation: every rotation period (off, k = 1, 2, 4, 8, 16) plus
// a "re-key without flush" fault run, driven through switches and KEY0 like on the board.
`timescale 1ns/1ps
module tb_p4;
    reg        clk = 0;  always #10 clk = ~clk;          // 50 MHz
    reg  [3:0] KEY = 4'hF;
    reg  [9:0] SW  = 10'h000;
    wire [9:0] LEDR;
    wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    top_p4 #(.DB_BITS(4)) dut (.CLOCK_50(clk), .KEY(KEY), .SW(SW), .LEDR(LEDR),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5));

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

    // akita's totals for each k (rekey_totals.csv)
    integer gk[0:5], gh[0:5], gm[0:5], gv[0:5], go[0:5], ge[0:5], gc[0:5], gf[0:5], gr[0:5];
    integer fd, m, rc;
    reg [8*200-1:0] line;
    initial begin
        fd = $fopen("vectors/rekey_totals.csv", "r");
        rc = $fgets(line, fd);                                // header
        for (m = 0; m < 6; m = m + 1)
            rc = $fscanf(fd, "%d,%d,%d,%d,%d,%d,%d,%d,%d\n",
                         gk[m], gh[m], gm[m], gv[m], go[m], ge[m], gc[m], gf[m], gr[m]);
        $fclose(fd);
    end

    task press(input integer b);
        begin KEY[b] = 1'b0; repeat (60) @(posedge clk); KEY[b] = 1'b1; repeat (60) @(posedge clk); end
    endtask

    reg [23:0] v [0:12];
    integer fails = 0, n;
    task run(input integer md, input fault);
        begin
            SW[6:4] = md; SW[9] = fault; repeat (5) @(posedge clk);
            press(1); press(0);
            wait (LEDR[2] === 1'b1); repeat (3) @(posedge clk);
            for (n = 0; n <= 12; n = n + 1) begin SW[3:0] = n; #1; v[n] = hex6(0); end
            SW[3:0] = 0;
            $display("  k=%2d%s: mism=%0d hits=%0d misses=%0d victimMiss=%0d otherMiss=%0d evict=%0d cross=%0d flushed=%0d rekeys=%0d cycles=%0d flushCyc=%0d checked=%0d",
                gk[md], fault ? " NO-FLUSH" : "         ", v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11]);
            if (!fault) begin
                if (v[0] != 0 || v[1] != gh[md] || v[2] != gm[md] || v[3] != gv[md] || v[4] != go[md] ||
                    v[5] != ge[md] || v[6] != gc[md] || v[7] != gf[md] || v[8] != gr[md] || v[11] != 32768) begin
                    fails = fails + 1;
                    $display("    EXPECTED hits=%0d misses=%0d victimMiss=%0d otherMiss=%0d evict=%0d cross=%0d flushed=%0d rekeys=%0d",
                             gh[md], gm[md], gv[md], go[md], ge[md], gc[md], gf[md], gr[md]);
                end
            end else if (v[0] == 0) fails = fails + 1;           // missing flush must be caught
        end
    endtask

    initial begin
        repeat (400) @(posedge clk);
        $display("T5-sim: live re-key + FlushPID, 32768 accesses");
        for (m = 0; m < 6; m = m + 1) run(m, 0);
        run(5, 1);                                            // k=16 without flush
        run(1, 1);                                            // k=1  without flush
        run(5, 0);                                            // back to normal
        $display("T5-sim: %s", fails == 0 ? "PASS" : "FAIL");
        $finish;
    end
endmodule
