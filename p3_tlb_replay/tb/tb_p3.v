// tb_p3.v - T4 in simulation: replay the trace through the board top like a person would
// (set SW8/SW9, press KEY0, read counters), and compare totals with akita's.
`timescale 1ns/1ps
module tb_p3;
    reg        clk = 0;  always #10 clk = ~clk;          // 50 MHz
    reg  [3:0] KEY = 4'hF;
    reg  [9:0] SW  = 10'h000;
    wire [9:0] LEDR;
    wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    top_p3 #(.DB_BITS(4)) dut (.CLOCK_50(clk), .KEY(KEY), .SW(SW), .LEDR(LEDR),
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

    // expected totals straight from akita's per-access outcomes in trace.hex
    reg [47:0] tr [0:32767];
    integer i, eh[0:1], es[0:1], ee[0:1], ec[0:1];
    initial begin
        $readmemh("vectors/trace.hex", tr);
        for (i = 0; i < 2; i = i + 1) begin eh[i] = 0; es[i] = 0; ee[i] = 0; ec[i] = 0; end
        for (i = 0; i < 32768; i = i + 1) begin
            eh[0] = eh[0] + tr[i][45]; es[0] = es[0] + tr[i][44]; ee[0] = ee[0] + tr[i][43]; ec[0] = ec[0] + tr[i][42];
            eh[1] = eh[1] + tr[i][41]; es[1] = es[1] + tr[i][40]; ee[1] = ee[1] + tr[i][39]; ec[1] = ec[1] + tr[i][38];
        end
    end

    task press(input integer b);
        begin KEY[b] = 1'b0; repeat (60) @(posedge clk); KEY[b] = 1'b1; repeat (60) @(posedge clk); end
    endtask

    reg [23:0] v [0:7];
    integer fails = 0;
    task run(input keyed, input fault);
        integer m;
        begin
            SW[8] = keyed; SW[9] = fault; repeat (5) @(posedge clk);
            press(1); press(0);
            wait (LEDR[2] === 1'b1); repeat (3) @(posedge clk);
            for (m = 0; m < 8; m = m + 1) begin SW[2:0] = m; #1; v[m] = hex6(0); end
            SW[2:0] = 0;
            $display("  %s%s: mismatches=%0d hits=%0d misses=%0d subfills=%0d evict=%0d cross=%0d cycles=%0d checked=%0d PASS=%b FAIL=%b",
                keyed ? "keyed    " : "published", fault ? "+fault" : "      ",
                v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], LEDR[0], LEDR[9]);
            if (!fault) begin
                if (v[0] != 0 || v[1] != eh[keyed] || v[3] != es[keyed] || v[4] != ee[keyed] || v[5] != ec[keyed] || v[7] != 32768) begin
                    fails = fails + 1;
                    $display("    expected hits=%0d subfills=%0d evict=%0d cross=%0d", eh[keyed], es[keyed], ee[keyed], ec[keyed]);
                end
            end else if (v[0] == 0) fails = fails + 1;          // the fault must be caught
        end
    endtask

    initial begin
        $timeformat(-3, 3, " ms", 10);
        repeat (400) @(posedge clk);                          // power-on clear of the TLB
        $display("T4-sim: TLB replay, 32768 accesses");
        run(0, 0);
        run(1, 0);
        run(0, 1);
        run(1, 1);
        run(0, 0);                                            // repeat after faults
        $display("T4-sim: %s", fails == 0 ? "PASS" : "FAIL");
        $display("sim time %t", $realtime);
        $finish;
    end
endmodule
