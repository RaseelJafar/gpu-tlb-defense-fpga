// tlb_region.v - 256-set x 8-way region TLB with true LRU (Phase 3)
//
// Hardware copy of akita's internal.RegionSet, the last-level TLB model used in
// the Phase Two simulations:
//   * one way = one 1 MB region of one tenant: {valid, pid, region VA[46:20]}
//     plus 16 sub-entry valid bits (one per 64 KB page of that region)
//   * hit      : region resident for this pid AND the 64 KB sub-entry valid
//   * sub-fill : region resident but sub-entry empty -> set the bit, no eviction
//   * replace  : region not resident -> evict the LRU way, install the region
//   * every hit / fill makes the way most-recently-used (true LRU)
//   * after clear the LRU order is way0 (oldest) .. way7, as in NewRegionSet
//
// One whole set (8 ways + LRU order = 392 bits) is one word of on-chip RAM.
// An access is a read-modify-write: 1 cycle read, 1 cycle update + write.
`timescale 1ns/1ps
module tlb_region (
    input  wire        clk,
    input  wire        clr,          // pulse: invalidate all sets (256 cycles)
    input  wire        fault_lru,    // test only: always evict way 0 instead of the LRU way
    input  wire        req,          // pulse: one access
    input  wire [7:0]  req_set,      // set index from keyed_index
    input  wire [1:0]  req_pid,
    input  wire [26:0] req_region,   // VA[46:20]
    input  wire [3:0]  req_sub,      // VA[19:16]
    output reg         busy = 1'b0,
    output reg         done = 1'b0,  // pulse: outcome below is valid
    output reg         hit = 1'b0,
    output reg         subfill = 1'b0,
    output reg         evict_valid = 1'b0,
    output reg         evict_cross = 1'b0
);
    localparam NW = 8, WAYW = 46, ORDW = 24, SETW = NW*WAYW + ORDW;   // 392 bits
    // way word: [45] valid, [44:43] pid, [42:16] region, [15:0] sub-entry valid bits
    // order   : [3i+2:3i] = way at LRU position i (i = 0 least recently used)
    localparam [ORDW-1:0] ORDER_INIT = {3'd7, 3'd6, 3'd5, 3'd4, 3'd3, 3'd2, 3'd1, 3'd0};

    reg [SETW-1:0] ram [0:255];

    localparam S_IDLE = 2'd0, S_LOOK = 2'd1, S_CLR = 2'd2;
    reg [1:0]  state = S_CLR;          // clear once after configuration
    reg [7:0]  clr_addr = 0;
    reg [7:0]  l_set;  reg [1:0] l_pid;  reg [26:0] l_region;  reg [3:0] l_sub;

    // ---------------- read port ----------------
    wire [7:0] rd_addr = (state == S_IDLE) ? req_set : l_set;
    reg  [SETW-1:0] rdata;
    always @(posedge clk) rdata <= ram[rd_addr];

    // ---------------- combinational update of one set ----------------
    reg  [WAYW-1:0] way   [0:NW-1];
    reg  [2:0]      order [0:NW-1];
    reg  [NW-1:0]   match;
    reg  [2:0]      mw, victim, touched;
    reg             any, sub_ok, c_hit, c_sub, c_ev, c_cross;
    reg  [15:0]     onehot;
    reg  [WAYW-1:0] nway  [0:NW-1];
    reg  [2:0]      norder[0:NW-1];
    reg  [SETW-1:0] wdata;
    integer i, pos;

    always @* begin
        for (i = 0; i < NW; i = i + 1) begin
            way[i]   = rdata[i*WAYW +: WAYW];
            order[i] = rdata[NW*WAYW + 3*i +: 3];
            match[i] = way[i][45] && way[i][44:43] == l_pid && way[i][42:16] == l_region;
        end
        any = |match;
        mw  = 3'd0;
        for (i = NW-1; i >= 0; i = i - 1) if (match[i]) mw = i;
        onehot  = 16'd1 << l_sub;
        sub_ok  = |(way[mw][15:0] & onehot);
        victim  = fault_lru ? 3'd0 : order[0];
        c_hit   = any & sub_ok;
        c_sub   = any & ~sub_ok;
        c_ev    = ~any & way[victim][45];
        c_cross = c_ev & (way[victim][44:43] != l_pid);
        touched = any ? mw : victim;

        for (i = 0; i < NW; i = i + 1) nway[i] = way[i];
        if (c_sub)     nway[mw]     = way[mw] | {30'd0, onehot};
        else if (!any) nway[victim] = {1'b1, l_pid, l_region, onehot};

        // visit(touched): remove it from the order and append it as MRU
        pos = 0;
        for (i = 0; i < NW; i = i + 1) if (order[i] == touched) pos = i;
        for (i = 0; i < NW-1; i = i + 1) norder[i] = (i < pos) ? order[i] : order[i+1];
        norder[NW-1] = touched;

        for (i = 0; i < NW; i = i + 1) begin
            wdata[i*WAYW +: WAYW]  = nway[i];
            wdata[NW*WAYW + 3*i +: 3] = norder[i];
        end
    end

    // ---------------- write port (single port, so it maps onto M10K) ----------------
    wire            we    = (state == S_LOOK) || (state == S_CLR);
    wire [7:0]      waddr = (state == S_LOOK) ? l_set : clr_addr;
    wire [SETW-1:0] wd    = (state == S_LOOK) ? wdata : {ORDER_INIT, {(NW*WAYW){1'b0}}};
    always @(posedge clk) if (we) ram[waddr] <= wd;

    // ---------------- control ----------------
    always @(posedge clk) begin
        done <= 1'b0;
        case (state)
            S_IDLE: begin
                busy <= 1'b0;
                if (clr) begin
                    state <= S_CLR; clr_addr <= 0; busy <= 1'b1;
                end else if (req) begin
                    l_set <= req_set; l_pid <= req_pid; l_region <= req_region; l_sub <= req_sub;
                    state <= S_LOOK; busy <= 1'b1;
                end
            end
            S_LOOK: begin
                hit         <= c_hit;
                subfill     <= c_sub;
                evict_valid <= c_ev;
                evict_cross <= c_cross;
                done        <= 1'b1;
                busy        <= 1'b0;
                state       <= S_IDLE;
            end
            default: begin // S_CLR: one set per cycle
                busy     <= 1'b1;
                clr_addr <= clr ? 8'd0 : clr_addr + 1'b1;
                if (!clr && clr_addr == 8'd255) begin state <= S_IDLE; busy <= 1'b0; end
            end
        endcase
    end
endmodule
