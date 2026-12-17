// tb_cost.v - functional check of the three T3 variants against the golden vectors
//   fixed  : must match every key-0 (published map) vector
//   linear : must match every vector after removing that key's offset
//   affine : must match every vector exactly
`timescale 1ns/1ps
module tb_cost;
    reg clk = 0; always #10 clk = ~clk;
    reg  [47:0]  vec  [0:9495];
    reg  [223:0] keys [0:15];
    reg  [26:0]  va; reg [223:0] key; reg we = 0;
    wire [7:0]   s0, s1, s2;
    cost_top #(.VARIANT(0)) v0 (.clk(clk), .va_in(va), .key_in(key), .key_we(we), .set_out(s0));
    cost_top #(.VARIANT(1)) v1 (.clk(clk), .va_in(va), .key_in(key), .key_we(we), .set_out(s1));
    cost_top #(.VARIANT(2)) v2 (.clk(clk), .va_in(va), .key_in(key), .key_we(we), .set_out(s2));
    integer i, n0, e0, e1, e2; reg [7:0] exp, off; reg [3:0] kid;
    initial begin
        $readmemh("vectors/index_vectors.hex", vec);
        $readmemh("vectors/keys.hex", keys);
        n0 = 0; e0 = 0; e1 = 0; e2 = 0;
        for (i = 0; i < 9496; i = i + 1) begin
            kid = vec[i][43:40]; exp = vec[i][7:0]; off = keys[kid][223:216];
            key = keys[kid]; we = 1; @(posedge clk); #1; we = 0;      // load key (re-key)
            va = vec[i][34:8];  @(posedge clk); #1;                   // va into input register
            @(posedge clk); #1;                                       // result register
            if (kid == 0) begin n0 = n0 + 1; if (s0 !== exp) e0 = e0 + 1; end
            if (s1 !== (exp ^ off)) e1 = e1 + 1;
            if (s2 !== exp) e2 = e2 + 1;
        end
        $display("T3-func: fixed  %0d key-0 vectors, %0d errors", n0, e0);
        $display("T3-func: linear 9496 vectors,  %0d errors", e1);
        $display("T3-func: affine 9496 vectors,  %0d errors", e2);
        $display("T3-func: %s", (e0 == 0 && e1 == 0 && e2 == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
