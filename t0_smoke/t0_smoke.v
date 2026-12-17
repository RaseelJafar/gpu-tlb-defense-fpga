// T0 smoke test for the Terasic DE1-SoC (Cyclone V 5CSEMA5F31C6)
//  LEDR[9]   blinks about once per 0.67 s  -> 50 MHz clock works
//  LEDR[8:0] follow SW[8:0]                -> switches + LEDs work
//  HEX0      shows SW[3:0] as 0..F         -> 7-segment works
//  HEX1      counts 0..F, one step per ~1.3 s
//  KEY0      (press) resets the HEX1 counter -> push-buttons work
module t0_smoke (
    input  wire       CLOCK_50,
    input  wire [3:0] KEY,     // active low
    input  wire [9:0] SW,
    output wire [9:0] LEDR,
    output wire [6:0] HEX0,    // active low segments
    output wire [6:0] HEX1
);
    reg [26:0] cnt = 27'd0;
    reg [3:0]  digit = 4'd0;
    reg        tick_d = 1'b0;

    always @(posedge CLOCK_50) begin
        cnt    <= cnt + 27'd1;
        tick_d <= cnt[26];
        if (!KEY[0])                     digit <= 4'd0;
        else if (cnt[26] && !tick_d)     digit <= digit + 4'd1;
    end

    assign LEDR[8:0] = SW[8:0];
    assign LEDR[9]   = cnt[24];

    hex7seg h0 (.val(SW[3:0]), .seg(HEX0));
    hex7seg h1 (.val(digit),   .seg(HEX1));
endmodule

// Hex digit -> 7-segment, segments g..a, active low (DE1-SoC)
module hex7seg (input wire [3:0] val, output reg [6:0] seg);
    always @* begin
        case (val)
            4'h0: seg = 7'b1000000; 4'h1: seg = 7'b1111001;
            4'h2: seg = 7'b0100100; 4'h3: seg = 7'b0110000;
            4'h4: seg = 7'b0011001; 4'h5: seg = 7'b0010010;
            4'h6: seg = 7'b0000010; 4'h7: seg = 7'b1111000;
            4'h8: seg = 7'b0000000; 4'h9: seg = 7'b0010000;
            4'hA: seg = 7'b0001000; 4'hB: seg = 7'b0000011;
            4'hC: seg = 7'b1000110; 4'hD: seg = 7'b0100001;
            4'hE: seg = 7'b0000110; default: seg = 7'b0001110;
        endcase
    end
endmodule
