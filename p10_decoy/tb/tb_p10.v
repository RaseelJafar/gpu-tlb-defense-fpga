// tb_p10.v - Phase 10 in simulation: runs the configurations given with +cfgs=a,b,c (cfg = SW7:4)
// through KEY0 and the switches, prints every counter (one RESULT line per run) and writes the attacker's
// probe matrix to sim_probe_<cfg>.csv (same layout as golden/probe_<cfg>.csv). Check with tools/check_sim_p10.py.
`timescale 1ns/1ps
module tb_p10;
    reg        clk = 0;  always #10 clk = ~clk;
    reg  [3:0] KEY = 4'hF;
    reg  [9:0] SW  = 10'h000;
    wire [9:0] LEDR;
    wire [6:0] HEX0, HEX1, HEX2, HEX3, HEX4, HEX5;
    wire [12:0] A;  wire [1:0] BA;  wire CAS_N, RAS_N, WE_N, CS_N, CKE, DCLK, LDQM, UDQM;
    wire [15:0] DQ;
    top_p10 #(.DB_BITS(4)) dut (
        .CLOCK_50(clk), .KEY(KEY), .SW(SW), .LEDR(LEDR),
        .HEX0(HEX0), .HEX1(HEX1), .HEX2(HEX2), .HEX3(HEX3), .HEX4(HEX4), .HEX5(HEX5),
        .DRAM_ADDR(A), .DRAM_BA(BA), .DRAM_CAS_N(CAS_N), .DRAM_RAS_N(RAS_N), .DRAM_WE_N(WE_N),
        .DRAM_CS_N(CS_N), .DRAM_CKE(CKE), .DRAM_CLK(DCLK), .DRAM_LDQM(LDQM), .DRAM_UDQM(UDQM), .DRAM_DQ(DQ));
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
    task press(input integer b);
        begin KEY[b] = 1'b0; repeat (60) @(posedge clk); KEY[b] = 1'b1; repeat (60) @(posedge clk); end
    endtask
    reg [23:0] v [0:15];
    integer n, c, cnt, i, ch, val, mul, fd, r, st;
    reg [8*40-1:0] fname;
    reg [8*200-1:0] cfgs;
    integer list [0:63];
    initial begin
        if (!$value$plusargs("cfgs=%s", cfgs)) cfgs = "0";
        cnt = 0; c = 0;
        // parse comma separated decimal list (right to left in the string register)
        begin : parse
            val = 0; mul = 1;
            for (i = 0; i < 200; i = i + 1) begin
                ch = cfgs[8*i +: 8];
                if (ch == 0) disable parse;
                if (ch == ",") begin list[cnt] = val; cnt = cnt + 1; val = 0; mul = 1; end
                else begin val = val + (ch - "0") * mul; mul = mul * 10; end
            end
        end
        list[cnt] = val; cnt = cnt + 1;
        repeat (300) @(posedge clk);
        for (c = cnt - 1; c >= 0; c = c - 1) begin
            SW = {2'b00, list[c][3:0], 4'h0}; repeat (5) @(posedge clk);
            press(0);
            wait (LEDR[2] === 1'b1); repeat (5) @(posedge clk);
            for (n = 0; n < 16; n = n + 1) begin
                SW[3:0] = n; repeat (4) @(posedge clk);
                v[n] = {seg2hex(HEX5), seg2hex(HEX4), seg2hex(HEX3), seg2hex(HEX2), seg2hex(HEX1), seg2hex(HEX0)};
            end
            $display("RESULT cfg=%0d mism=%0d obs=%0d ptot=%0d vins=%0d dins=%0d vevd=%0d aevv=%0d aevd=%0d cycles=%0d dcyc=%0d sig=%0d pass=%0d",
                     list[c], v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], dut.sig, LEDR[0]);
            $sformat(fname, "sim_probe_%0d.csv", list[c]);
            fd = $fopen(fname, "w");
            for (r = 0; r < v[1]; r = r + 1) begin
                for (st = 0; st < 256; st = st + 1)
                    $fwrite(fd, "%0d%s", dut.pram[{r[8:0], st[7:4]}][4*st[3:0] +: 4], (st == 255) ? "\n" : ",");
            end
            $fclose(fd);
            $fflush;
        end
        $finish;
    end
endmodule
