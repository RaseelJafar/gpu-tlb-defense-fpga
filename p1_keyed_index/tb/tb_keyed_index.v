// tb_keyed_index.v - Test T1: keyed_index.v vs akita keyedMap, bit for bit
`timescale 1ns/1ps
module tb_keyed_index;
    localparam W = 27, NK = 16;
    localparam NV_MAX = 16384;

    reg clk = 1'b0;
    always #10 clk = ~clk;                       // 50 MHz, as on the DE1-SoC

    reg [8*W+7:0] keys [0:NK-1];                 // {offset, row7..row0}
    reg [47:0]    vec  [0:NV_MAX-1];             // {key_id, 5'b0, va_hi, expected}
    reg [W-1:0]   va;
    reg [8*W-1:0] rows;
    reg [7:0]     off, exp_set, kid;
    wire [7:0]    set_idx;
    integer i, nv, errors, per_key_err [0:NK-1], k;

    keyed_index #(.W(W)) dut (.clk(clk), .va_hi(va), .rows(rows), .offset(off), .set_idx(set_idx));

    initial begin
        for (i = 0; i < NV_MAX; i = i + 1) vec[i] = 48'hxxxxxxxxxxxx;
        $readmemh("vectors/keys.hex", keys);
        $readmemh("vectors/index_vectors.hex", vec);
        nv = 0;
        while (nv < NV_MAX && vec[nv] !== 48'hxxxxxxxxxxxx) nv = nv + 1;
        errors = 0;
        for (k = 0; k < NK; k = k + 1) per_key_err[k] = 0;

        for (i = 0; i < nv; i = i + 1) begin
            kid = vec[i][47:40]; va = vec[i][34:8]; exp_set = vec[i][7:0];
            {off, rows} = keys[kid];
            @(posedge clk); #1;                  // result registered on this edge
            if (set_idx !== exp_set) begin
                errors = errors + 1;
                per_key_err[kid] = per_key_err[kid] + 1;
                if (errors <= 10)
                    $display("MISMATCH i=%0d key=%0d va_hi=%h got=%0d exp=%0d", i, kid, va, set_idx, exp_set);
            end
        end
        $display("per-key errors:");
        for (k = 0; k < NK; k = k + 1) $display("  key %0d: %0d", k, per_key_err[k]);
        $display("T1: %0d vectors, %0d keys, %0d errors -> %s", nv, NK, errors, errors == 0 ? "PASS" : "FAIL");
        $timeformat(-6, 2, " us", 10);
        $display("simulated time: %t at 50 MHz (one vector per clock)", $time);
        $finish;
    end
endmodule
