`timescale 1ns/1ps
module tb_p5;
    reg clk = 0, rst = 1, start = 0;
    reg fp19 = 0, fhp = 0, fnm = 0;
    reg [7:0] rsel = 0;
    wire [52:0] rrec;
    wire busy, done, la, idft, idiv, atk;
    wire [31:0] c [0:15];
    always #10 clk = ~clk;
    p5_core dut(.clk(clk), .rst(rst), .start(start), .f_period19(fp19), .f_hpoff(fhp), .f_nomean(fnm),
        .rsel(rsel), .rrec(rrec), .busy(busy), .done(done), .last_alarm(la), .in_dft(idft), .in_div(idiv), .atk_run(atk),
        .c_pref(c[0]), .c_smis(c[1]), .c_amis(c[2]), .c_runs(c[3]), .c_benf(c[4]), .c_atkf(c[5]), .c_afif(c[6]),
        .c_benany(c[7]), .c_ben60(c[8]), .c_atklat(c[9]), .c_afilat(c[10]), .c_bins(c[11]),
        .c_cyc(c[12]), .c_dmax(c[13]), .c_davg(c[14]), .c_sig(c[15]));
    integer i, f, mode;
    task run(input [2:0] fl);
        begin
            {fp19, fhp, fnm} = fl;
            @(posedge clk) start = 1; @(posedge clk) start = 0;
            @(posedge clk); while (!done) @(posedge clk);
            $write("RESULT mode=%0d", fl);
            for (i = 0; i < 16; i = i + 1) $write(" %0d", c[i]);
            $write("\n"); $fflush;
        end
    endtask
    initial begin
        repeat (4) @(posedge clk); rst = 0;
        run(3'b000);
        f = $fopen("logs/tb_runs.csv", "w");
        for (i = 0; i < 168; i = i + 1) begin
            rsel = i; @(posedge clk); @(posedge clk); @(posedge clk);
            $fwrite(f, "%0d,%0d,%0d,%0d,%0d,%0d\n", i, rrec[6:0], rrec[13:7], rrec[14], rrec[45:15], rrec[52:46]);
        end
        $fclose(f);
        if ($test$plusargs("faults")) begin
            run(3'b001); run(3'b010); run(3'b011); run(3'b100); run(3'b101); run(3'b110); run(3'b111);
        end
        $finish;
    end
endmodule
