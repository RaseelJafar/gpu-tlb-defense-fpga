// sdram_model.v - behavioural IS42S16320F-like SDR SDRAM for simulation (Phase 4b)
//
// Sees the pins through the delays given in tb_p4b.v (clock and commands +4 ns,
// read data back to the FPGA +1 ns). Read data is driven from tAC = 5.4 ns after
// edge R+CL-1 until tOH = 2.7 ns after edge R+CL, and is X outside that window,
// so a wrong capture cycle in the controller shows up as walk errors.
// Every command is checked against the timing rules; violations are counted.
`timescale 1ns/1ps
module sdram_model (
    input  wire        clk,
    input  wire        cs_n, ras_n, cas_n, we_n,
    input  wire [1:0]  ba,
    input  wire [12:0] a,
    input  wire [15:0] dq_in,       // what the FPGA drives (delayed)
    output reg  [15:0] dq_out = 16'hzzzz
);
    localparam CL = 3, T_RCD = 2, T_RP = 2, T_RC = 4, T_WR = 2, REF_MAX = 400;
    reg [15:0] mem [0:(1<<21)-1];
    integer n = 0;                       // edge counter
    integer violations = 0, reads = 0, writes = 0, refreshes = 0, acts = 0;
    integer last_ref = -1, mode_ok = 0;
    integer open_at  [0:3];              // edge of last ACT, -1 = bank idle
    integer free_at  [0:3];              // earliest edge for the next ACT
    reg [12:0] row [0:3];
    integer i;
    initial for (i = 0; i < 4; i = i + 1) begin open_at[i] = -1; free_at[i] = 0; end

    // scheduled read data: word w becomes valid tAC after edge rd_edge[w]
    reg [15:0] rq_data [0:1];
    integer    rq_edge [0:1];
    initial begin rq_edge[0] = -10; rq_edge[1] = -10; end
    reg        wr_pending = 1'b0;
    reg [20:0] wr_addr;

    task bad(input [8*48-1:0] what);
        begin
            violations = violations + 1;
            if (violations <= 10) $display("  SDRAM VIOLATION at edge %0d: %0s", n, what);
        end
    endtask

    wire [3:0] cmd = {cs_n, ras_n, cas_n, we_n};
    always @(posedge clk) begin
        n = n + 1;
        // second word of a write burst
        if (wr_pending) begin mem[wr_addr + 1] = dq_in; wr_pending = 1'b0; end
        case (cmd)
            4'b0011: begin                                       // ACTIVE
                acts = acts + 1;
                if (open_at[ba] != -1) bad("ACT to an open bank");
                if (n < free_at[ba])   bad("ACT before tRP/tRC");
                open_at[ba] = n; row[ba] = a;
            end
            4'b0101, 4'b0100: begin                              // READ / WRITE
                if (open_at[ba] == -1)          bad("RD/WR to an idle bank");
                else if (n - open_at[ba] < T_RCD) bad("RD/WR before tRCD");
                if (!a[10])                     bad("RD/WR without auto-precharge");
                if (a[0])                       bad("odd column for a BL2 burst");
                if (row[ba][12:9] != 0)         bad("address beyond the model");
                if (cmd == 4'b0101) begin
                    reads = reads + 1;
                    rq_data[0] = mem[{row[ba][8:0], ba, a[9:0]}];
                    rq_data[1] = mem[{row[ba][8:0], ba, a[9:0]} + 1];
                    rq_edge[0] = n + CL - 1; rq_edge[1] = n + CL;
                    free_at[ba] = n + 2 + T_RP;                  // auto-precharge after the burst
                end else begin
                    writes = writes + 1;
                    wr_addr = {row[ba][8:0], ba, a[9:0]};
                    mem[wr_addr] = dq_in; wr_pending = 1'b1;
                    free_at[ba] = n + 1 + T_WR + T_RP;
                end
                if (free_at[ba] < open_at[ba] + T_RC) free_at[ba] = open_at[ba] + T_RC;
                open_at[ba] = -1;
            end
            4'b0010: for (i = 0; i < 4; i = i + 1) begin open_at[i] = -1; free_at[i] = n + T_RP; end  // PRECHARGE
            4'b0001: begin                                       // AUTO REFRESH
                for (i = 0; i < 4; i = i + 1) if (open_at[i] != -1 || n < free_at[i]) bad("REF with a bank busy");
                if (mode_ok && last_ref != -1 && n - last_ref > REF_MAX) bad("refresh interval too long");
                last_ref = n; refreshes = refreshes + 1;
                for (i = 0; i < 4; i = i + 1) free_at[i] = n + 4;
            end
            4'b0000: begin                                       // MODE REGISTER SET
                if (a[6:4] != CL || a[2:0] != 3'b001 || a[3] || a[9]) bad("unexpected mode register");
                mode_ok = 1;
            end
            default: ;                                           // NOP / deselect
        endcase
        // read data bus: old word invalid tOH after the edge, new word valid tAC after it
        fork
            begin #2.7 if (n - 1 == rq_edge[1]) dq_out = 16'hzzzz;
                       else if (n - 1 == rq_edge[0]) dq_out = 16'hxxxx; end
            begin #5.4 if (n == rq_edge[0]) dq_out = rq_data[0];
                       else if (n == rq_edge[1]) dq_out = rq_data[1]; end
        join_none
    end
endmodule
