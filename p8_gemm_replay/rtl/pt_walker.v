// pt_walker.v - 4-level page tables in SDRAM + a hardware page-table walker (Phase 4b)
//
// Page table (per tenant p = 1, 2), radix over VA[46:16] (64 KB pages):
//   L0 index VA[46:38] (9 bits)  -> pointer to the L1 table
//   L1 index VA[37:29] (9 bits)  -> pointer to an L2 table
//   L2 index VA[28:20] (9 bits)  -> pointer to an L3 table (one per 1 MB region)
//   L3 index VA[19:16] (4 bits)  -> leaf entry for the 64 KB page
// Each entry is 32 bits = 2 SDRAM words: {valid, level tag[5:0], next base / leaf[24:0]}.
//
// INIT writes every entry the trace can reach: both tenants, 4,096 regions each,
// 16 pages per region (139,282 writes). WALK follows the pointers it READS from
// SDRAM, one dependent read per level, then checks that the leaf it found is
// the leaf that belongs to (pid, VA). A wrong or missing entry is a walk error.
`timescale 1ns/1ps
module pt_walker #(
    parameter [8:0] L0IDX = 9'd448      // VA[46:38] of the mapped space (Phase 8 GEMM: 0)
) (
    input  wire        clk,
    input  wire        init_start,       // pulse: (re)write all page tables
    input  wire        fault_leaf,       // test: tenant 2 leaves written with bit 0 flipped
    input  wire        walk_start,       // pulse: walk (walk_pid, walk_vp)
    input  wire [1:0]  walk_pid,
    input  wire [30:0] walk_vp,          // VA[46:16]
    output reg         busy = 1'b0,
    output reg         init_done = 1'b0, // pulse
    output reg         walk_done = 1'b0, // pulse
    output reg         walk_err  = 1'b0, // valid with walk_done
    // SDRAM controller port
    input  wire        m_ready,
    output reg         m_req = 1'b0,
    output reg         m_we  = 1'b0,
    output reg  [24:0] m_addr = 0,
    output reg  [31:0] m_wdata = 0,
    input  wire        m_done,
    input  wire [31:0] m_rdata
);
    // ---------------- table layout (word addresses) ----------------
    function [24:0] l0base(input [1:0] p);              l0base = {13'd0, p, 10'd0};                       endfunction
    function [24:0] l1base(input [1:0] p);              l1base = 25'h10000 + {13'd0, p, 10'd0};           endfunction
    function [24:0] l2base(input [1:0] p, input [2:0] i); l2base = 25'h20000 + {10'd0, p, i, 10'd0};      endfunction
    function [24:0] l3base(input [1:0] p, input [11:0] r); l3base = 25'h100000 + {6'd0, p, r, 5'd0};      endfunction
    function [31:0] ptr(input [5:0] lvl, input [24:0] b); ptr = {1'b1, lvl, b};                          endfunction
    function [31:0] leaf(input [1:0] p, input [11:0] r, input [3:0] s);
        leaf = {1'b1, 6'h3F, p, r, s, 7'h55};
    endfunction

    localparam I_L0 = 2'd0, I_L1 = 2'd1, I_L2 = 2'd2, I_L3 = 2'd3;
    localparam S_IDLE = 3'd0, S_IREQ = 3'd1, S_IWAIT = 3'd2, S_WREQ = 3'd3, S_WWAIT = 3'd4;
    reg [2:0]  state = S_IDLE;

    // ---------------- init enumerator ----------------
    reg [1:0]  iph = I_L0;     // which level is being written
    reg        ipid = 1'b0;    // 0 -> tenant 1, 1 -> tenant 2
    reg [15:0] icnt = 0;
    reg        lfault = 1'b0;
    wire [1:0] ip = ipid ? 2'd2 : 2'd1;
    wire [15:0] ilast = (iph == I_L0) ? 16'd0 : (iph == I_L1) ? 16'd7 : (iph == I_L2) ? 16'd4095 : 16'd65535;

    reg [24:0] iaddr; reg [31:0] idata;
    always @* begin
        case (iph)
            I_L0: begin iaddr = l0base(ip) + {15'd0, L0IDX, 1'b0};   idata = ptr(6'd1, l1base(ip)); end
            I_L1: begin iaddr = l1base(ip) + {20'd0, icnt[2:0], 1'b0}; idata = ptr(6'd2, l2base(ip, icnt[2:0])); end
            I_L2: begin iaddr = l2base(ip, icnt[11:9]) + {15'd0, icnt[8:0], 1'b0}; idata = ptr(6'd3, l3base(ip, icnt[11:0])); end
            default: begin
                iaddr = l3base(ip, icnt[15:4]) + {20'd0, icnt[3:0], 1'b0};
                idata = leaf(ip, icnt[15:4], icnt[3:0]) ^ {31'd0, (lfault && ipid)};
            end
        endcase
    end

    // ---------------- walk ----------------
    reg [1:0]  wl = 0;          // level being read
    reg [1:0]  wp = 0;
    reg [30:0] wv = 0;
    reg [24:0] wbase = 0;
    wire [8:0] idx0 = wv[30:22], idx1 = wv[21:13], idx2 = wv[12:4];
    wire [3:0] idx3 = wv[3:0];
    wire [31:0] want_leaf = leaf(wp, {idx1[2:0], idx2}, idx3);
    reg [24:0] waddr;
    always @* case (wl)
        2'd0: waddr = l0base(wp) + {15'd0, idx0, 1'b0};
        2'd1: waddr = wbase + {15'd0, idx1, 1'b0};
        2'd2: waddr = wbase + {15'd0, idx2, 1'b0};
        default: waddr = wbase + {20'd0, idx3, 1'b0};
    endcase

    always @(posedge clk) begin
        m_req <= 1'b0;
        init_done <= 1'b0;
        walk_done <= 1'b0;
        case (state)
            S_IDLE: if (init_start) begin
                        iph <= I_L0; ipid <= 1'b0; icnt <= 0; lfault <= fault_leaf;
                        busy <= 1'b1; state <= S_IREQ;
                    end else if (walk_start) begin
                        wp <= walk_pid; wv <= walk_vp; wl <= 2'd0;
                        busy <= 1'b1; state <= S_WREQ;
                    end
            // ---- init: one write per entry ----
            S_IREQ: if (m_ready && !m_req) begin
                        m_req <= 1'b1; m_we <= 1'b1; m_addr <= iaddr; m_wdata <= idata;
                        state <= S_IWAIT;
                    end
            S_IWAIT: if (m_done) begin
                        if (icnt != ilast) begin icnt <= icnt + 1'b1; state <= S_IREQ; end
                        else if (!ipid)    begin ipid <= 1'b1; icnt <= 0; state <= S_IREQ; end
                        else if (iph != I_L3) begin iph <= iph + 1'b1; ipid <= 1'b0; icnt <= 0; state <= S_IREQ; end
                        else begin busy <= 1'b0; init_done <= 1'b1; state <= S_IDLE; end
                    end
            // ---- walk: one dependent read per level ----
            S_WREQ: if (m_ready && !m_req) begin
                        m_req <= 1'b1; m_we <= 1'b0; m_addr <= waddr;
                        state <= S_WWAIT;
                    end
            S_WWAIT: if (m_done) begin
                        if (wl != 2'd3) begin
                            if (!m_rdata[31] || m_rdata[30:25] != {4'd0, wl} + 6'd1) begin   // bad pointer
                                walk_err <= 1'b1; walk_done <= 1'b1; busy <= 1'b0; state <= S_IDLE;
                            end else begin
                                wbase <= m_rdata[24:0]; wl <= wl + 1'b1; state <= S_WREQ;
                            end
                        end else begin
                            walk_err  <= (m_rdata != want_leaf);
                            walk_done <= 1'b1; busy <= 1'b0; state <= S_IDLE;
                        end
                    end
            default: state <= S_IDLE;
        endcase
    end
endmodule
