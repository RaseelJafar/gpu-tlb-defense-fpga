// tb_top.v - T2 in simulation: drive the board top exactly like a person would
// (press KEY0, read the LEDs/counters), once normally and once with SW9 fault on.
`timescale 1ns/1ps
module tb_top;
    reg        clk = 0;
    reg  [3:0] KEY = 4'hF;
    reg  [9:0] SW  = 10'h000;
    wire [9:0] LEDR;
    wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    always #10 clk = ~clk;                               // 50 MHz

    top_de1soc #(.DB_BITS(4)) dut (.CLOCK_50(clk), .KEY(KEY), .SW(SW), .LEDR(LEDR),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5));

    // decode an active-low 7-seg pattern back to a hex digit (checks the display path too)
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
    function [15:0] hex4; input dummy; hex4 = {seg2hex(HEX3), seg2hex(HEX2), seg2hex(HEX1), seg2hex(HEX0)}; endfunction

    task press(input integer b);
        begin
            KEY[b] = 1'b0; repeat (60) @(posedge clk);
            KEY[b] = 1'b1; repeat (60) @(posedge clk);
        end
    endtask

    reg [15:0] disp [0:3];
    task run(input fault, output [15:0] err, output [15:0] chk, output [15:0] cyc, output [15:0] sg);
        integer m;
        begin
            SW[9] = fault; repeat (5) @(posedge clk);
            press(1);                                    // KEY1 clear
            press(0);                                    // KEY0 start
            wait (LEDR[2] === 1'b1);
            repeat (3) @(posedge clk);
            for (m = 0; m < 4; m = m + 1) begin
                SW[1:0] = m; #1; disp[m] = hex4(0);
            end
            SW[1:0] = 0;
            err = disp[0]; chk = disp[1]; cyc = disp[2]; sg = disp[3];
            $display("  SW9=%0d : errors=%h checked=%h (%0d) cycles=%h (%0d) sig=%h first_bad_key=%h%h LEDR0(PASS)=%b LEDR9(FAIL)=%b",
                     fault, err, chk, chk, cyc, cyc, sg, seg2hex(HEX5), seg2hex(HEX4), LEDR[0], LEDR[9]);
        end
    endtask

    reg [15:0] e0, c0, y0, s0, e1, c1, y1, s1, e2, c2, y2, s2;
    initial begin
        $timeformat(-6, 2, " us", 10);
        repeat (20) @(posedge clk);
        $display("T2-sim: board top, %0d vectors", dut.NV);
        run(0, e0, c0, y0, s0);
        run(1, e1, c1, y1, s1);
        run(0, e2, c2, y2, s2);                          // back to normal: must match run 1
        if (e0 == 0 && c0 == dut.NV && e1 != 0 && e2 == 0 && s2 == s0 && LEDR[0] && !LEDR[9])
            $display("T2-sim: PASS (normal 0 errors, fault caught with %0d errors, repeat run identical, sig=%h)", e1, s0);
        else
            $display("T2-sim: FAIL");
        $display("sim time %t", $realtime);
        $finish;
    end
    initial begin #50_000_000; $display("T2-sim: TIMEOUT"); $finish; end
endmodule
