// sdram_ctrl.v - simple closed-page controller for the DE1-SoC SDRAM (Phase 4b)
//
// Chip: ISSI IS42S16320F, 64 MB = 32M x 16, 4 banks, 8192 rows, 1024 columns.
// Word address (25 bits) = {row[12:0], bank[1:0], col[9:0]}.
// One request moves one 32-bit word = a burst of 2 x 16 bits (BL = 2).
// Every access opens its row and closes it again (READ/WRITE with auto-
// precharge), so each access pays the full DRAM row cost. That is the
// behaviour of a page walk, whose reads are scattered and dependent.
//
// Timing at 50 MHz (20 ns per cycle), all rounded up with margin:
//   tRCD = 2, tRP = 2, tRFC = 5, tMRD = 2, write recovery = 2 cycles, CAS latency 3
//   auto refresh every 380 cycles (7.6 us < 7.8 us), power-up wait 200 us.
//
// Clocking: the SDRAM clock (DRAM_CLK) comes from the PLL 3 ns ahead of the
// logic clock. Commands are launched on the logic clock and meet setup/hold
// at the SDRAM; read data is captured by the input register at the end of
// cycle READ+CL (sample_late = 0) or one cycle later (sample_late = 1, a
// fallback that can be chosen on the board with SW8 without recompiling).
`timescale 1ns/1ps
module sdram_ctrl #(
    parameter INIT_WAIT = 10000,   // 200 us at 50 MHz
    parameter REF_EVERY = 380,     // cycles between auto refreshes
    parameter CL        = 3        // CAS latency
) (
    input  wire        clk,
    input  wire        sample_late,
    input  wire        req,         // one-cycle pulse while ready; held until served
    input  wire        we,
    input  wire [24:0] addr,        // word address, even (BL2 pair)
    input  wire [31:0] wdata,       // {high word, low word}; low word at addr
    output wire        ready,
    output reg         done = 1'b0, // pulse: write finished or rdata valid
    output reg  [31:0] rdata = 0,
    output reg         init_done = 1'b0,
    output reg  [23:0] refreshes = 0,
    // SDRAM pins
    output reg  [12:0] sd_a = 0,
    output reg  [1:0]  sd_ba = 0,
    output reg         sd_cs_n = 1'b1,
    output reg         sd_ras_n = 1'b1,
    output reg         sd_cas_n = 1'b1,
    output reg         sd_we_n = 1'b1,
    output wire        sd_cke,
    output wire [1:0]  sd_dqm,
    inout  wire [15:0] sd_dq
);
    localparam T_RP = 2, T_RCD = 2, T_RFC = 5, T_MRD = 2;
    localparam [12:0] MODE = {3'b000, 1'b0, 2'b00, 3'd3, 1'b0, 3'b001};  // burst write, CL3, sequential, BL2

    assign sd_cke = 1'b1;
    assign sd_dqm = 2'b00;

    // data bus: registered output, registered enable, registered input
    reg  [15:0] dq_out = 0;
    reg         dq_oe  = 1'b0;
    reg  [15:0] dq_in  = 0;
    assign sd_dq = dq_oe ? dq_out : 16'hzzzz;
    always @(posedge clk) dq_in <= sd_dq;

    // command helper values {cs_n, ras_n, cas_n, we_n}
    localparam [3:0] C_NOP = 4'b0111, C_ACT = 4'b0011, C_RD = 4'b0101, C_WR = 4'b0100,
                     C_PRE = 4'b0010, C_REF = 4'b0001, C_MRS = 4'b0000;

    localparam S_PWR = 4'd0, S_IPRE = 4'd1, S_IREF = 4'd2, S_IMRS = 4'd3, S_WAIT = 4'd4,
               S_IDLE = 4'd5, S_ACTW = 4'd6, S_RW = 4'd7, S_WR2 = 4'd8, S_RD = 4'd9;
    reg [3:0]  state = S_PWR, after = S_IDLE;
    reg [15:0] wcnt = 0;
    reg [3:0]  nref = 0;
    reg [8:0]  refc = 0;
    reg        ref_due = 1'b0;
    reg        l_we = 1'b0;
    reg [24:0] l_addr = 0;
    reg [31:0] l_wdata = 0;
    reg [3:0]  rcnt = 0;
    reg        pend = 1'b0;          // request waiting (a refresh may go first)
    reg        p_we = 1'b0;
    reg [24:0] p_addr = 0;
    reg [31:0] p_wdata = 0;

    assign ready = (state == S_IDLE) && !pend && init_done;

    task cmd(input [3:0] c);
        {sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n} <= c;
    endtask

    wire [3:0] cap0 = CL + 1 + sample_late;    // cycle (after READ) holding word 0 in dq_in
    wire [3:0] cap1 = CL + 2 + sample_late;

    always @(posedge clk) begin
        done <= 1'b0;
        cmd(C_NOP);
        dq_oe <= 1'b0;

        // refresh timer runs once initialised
        if (init_done) begin
            if (refc == REF_EVERY - 1) begin refc <= 0; ref_due <= 1'b1; end
            else refc <= refc + 1'b1;
        end

        case (state)
            // ---------------- power-up sequence ----------------
            S_PWR:  if (wcnt == INIT_WAIT - 1) begin wcnt <= 0; state <= S_IPRE; end
                    else wcnt <= wcnt + 1'b1;
            S_IPRE: begin
                        cmd(C_PRE); sd_a[10] <= 1'b1;                 // precharge all banks
                        wcnt <= T_RP - 1; after <= S_IREF; nref <= 0; state <= S_WAIT;
                    end
            S_IREF: begin
                        cmd(C_REF);
                        nref <= nref + 1'b1;
                        wcnt <= T_RFC - 1; after <= (nref == 4'd7) ? S_IMRS : S_IREF; state <= S_WAIT;
                    end
            S_IMRS: begin
                        cmd(C_MRS); sd_ba <= 2'b00; sd_a <= MODE;
                        wcnt <= T_MRD - 1; after <= S_IDLE; state <= S_WAIT;
                        init_done <= 1'b1;
                    end
            S_WAIT: if (wcnt == 0) state <= after; else wcnt <= wcnt - 1'b1;

            // ---------------- normal operation ----------------
            S_IDLE: if (ref_due) begin
                        cmd(C_REF); ref_due <= 1'b0; refreshes <= refreshes + 1'b1;
                        wcnt <= T_RFC - 1; after <= S_IDLE; state <= S_WAIT;
                    end else if (pend) begin
                        pend <= 1'b0;
                        l_we <= p_we; l_addr <= p_addr; l_wdata <= p_wdata;
                        cmd(C_ACT); sd_ba <= p_addr[11:10]; sd_a <= p_addr[24:12];   // open the row
                        wcnt <= T_RCD - 2; state <= S_ACTW;
                    end
            S_ACTW: if (wcnt == 0) state <= S_RW; else wcnt <= wcnt - 1'b1;
            S_RW:   begin
                        sd_ba <= l_addr[11:10];
                        sd_a  <= {2'b00, 1'b1, l_addr[9:0]};                  // A10 = auto-precharge
                        if (l_we) begin
                            cmd(C_WR); dq_out <= l_wdata[15:0]; dq_oe <= 1'b1;
                            state <= S_WR2;
                        end else begin
                            cmd(C_RD); rcnt <= 0; state <= S_RD;
                        end
                    end
            S_WR2:  begin                                                     // second data word
                        dq_out <= l_wdata[31:16]; dq_oe <= 1'b1;
                        wcnt <= 4'd2 + T_RP - 1;                              // write recovery + precharge
                        after <= S_IDLE; state <= S_WAIT; done <= 1'b1;
                    end
            S_RD:   begin
                        rcnt <= rcnt + 1'b1;
                        if (rcnt == cap0) rdata[15:0]  <= dq_in;
                        if (rcnt == cap1) begin
                            rdata[31:16] <= dq_in; done <= 1'b1; state <= S_IDLE;
                        end
                    end
            default: state <= S_IDLE;
        endcase

        if (req) begin pend <= 1'b1; p_we <= we; p_addr <= addr; p_wdata <= wdata; end
    end
endmodule
