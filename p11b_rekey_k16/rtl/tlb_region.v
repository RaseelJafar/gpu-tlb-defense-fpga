// tlb_region.v - 256-set x 8-way region TLB with true LRU + FlushPID (Phase 4)
//
// Phase 4 adds FLUSH: drop every way owned by one tenant, as akita's
// TLB.FlushPID does after a re-key. Ways are scanned in order 0..7 and each
// dropped way is moved to the LRU end (akita's Invalidate/moveToLRU), so the
// new order is: dropped ways in descending way number, then the others in
// their old order. A flush scans all 256 sets, 2 cycles per set (512 cycles).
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
// Phase 10 adds evict_pid (which tenant lost the evicted way: victim, attacker or decoy).
//
// Phase 9 adds two attacker operations (req_op), as akita's tlb_probe.go:
//   * probe (1): is this tenant's region resident in the set? read-only (no insert, no LRU change)
//   * prime (2): if the region is resident, nothing; else evict the LRU way, install the region
//                (sub-entry req_sub) and make it most recent (akita TLB.Prime)
//
// One whole set (8 ways + LRU order = 392 bits) is one word of on-chip RAM.
// An access is a read-modify-write: 1 cycle read, 1 cycle update + write.
`timescale 1ns/1ps
module tlb_region (
    input  wire        clk,
    input  wire        clr,          // pulse: invalidate all sets (256 cycles)
    input  wire        fault_lru,    // test only: always evict way 0 instead of the LRU way
    input  wire        flush,        // pulse: FlushPID(flush_pid) over all 256 sets
    input  wire [1:0]  flush_pid,
    input  wire        req,          // pulse: one access
    input  wire [7:0]  req_set,      // set index from keyed_index
    input  wire [1:0]  req_pid,
    input  wire [26:0] req_region,   // VA[46:20]
    input  wire [3:0]  req_sub,      // VA[19:16]
    input  wire [1:0]  req_op,       // 0 access, 1 probe (read-only), 2 prime
    output reg         busy = 1'b0,
    output reg         done = 1'b0,  // pulse: outcome below is valid
    output reg         hit = 1'b0,
    output reg         subfill = 1'b0,
    output reg         evict_valid = 1'b0,
    output reg         evict_cross = 1'b0,
    output reg  [1:0]  evict_pid = 2'd0, // Phase 10: tenant of the evicted way (valid with evict_valid)
    output reg  [11:0] flushed = 0   // ways dropped by the last flush (valid when done)
);
    localparam NW = 8, WAYW = 46, ORDW = 24, SETW = NW*WAYW + ORDW;   // 392 bits
    // way word: [45] valid, [44:43] pid, [42:16] region, [15:0] sub-entry valid bits
    // order   : [3i+2:3i] = way at LRU position i (i = 0 least recently used)
    localparam [ORDW-1:0] ORDER_INIT = {3'd7, 3'd6, 3'd5, 3'd4, 3'd3, 3'd2, 3'd1, 3'd0};

    (* ramstyle = "M10K" *) reg [SETW-1:0] ram [0:255];   // Phase 6: keep it in M10K in the merged design

    localparam S_IDLE = 3'd0, S_LOOK = 3'd1, S_CLR = 3'd2, S_FRD = 3'd3, S_FWR = 3'd4;
    reg [2:0]  state = S_CLR;          // clear once after configuration
    reg [7:0]  clr_addr = 0, fl_addr = 0;
    reg [1:0]  fl_pid = 0;
    reg [7:0]  l_set;  reg [1:0] l_pid;  reg [26:0] l_region;  reg [3:0] l_sub;  reg [1:0] l_op;

    // ---------------- read port ----------------
    wire [7:0] rd_addr = (state == S_IDLE) ? req_set : (state == S_FRD) ? fl_addr : l_set;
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

    // ---------------- combinational flush of one set ----------------
    reg  [NW-1:0]   F;
    reg  [2:0]      forder [0:NW-1];
    reg  [SETW-1:0] fdata;
    reg  [3:0]      fcount;
    integer j, k;
    always @* begin
        fcount = 0;
        for (j = 0; j < NW; j = j + 1) begin
            F[j]   = way[j][45] && way[j][44:43] == fl_pid;
            fcount = fcount + F[j];
        end
        for (j = 0; j < NW; j = j + 1) forder[j] = 3'd0;
        k = 0;
        for (j = NW-1; j >= 0; j = j - 1) if (F[j])         begin forder[k] = j;        k = k + 1; end
        for (j = 0; j < NW; j = j + 1)    if (!F[order[j]]) begin forder[k] = order[j]; k = k + 1; end
        for (j = 0; j < NW; j = j + 1) begin
            fdata[j*WAYW +: WAYW]       = F[j] ? {WAYW{1'b0}} : way[j];
            fdata[NW*WAYW + 3*j +: 3]   = forder[j];
        end
    end

    // ---------------- write port (single port, so it maps onto M10K) ----------------
    wire            we    = (state == S_LOOK) || (state == S_CLR) || (state == S_FWR);
    wire [7:0]      waddr = (state == S_LOOK) ? l_set : (state == S_FWR) ? fl_addr : clr_addr;
    wire            keep  = (l_op == 2'd1) || (l_op == 2'd2 && any);      // probe, or prime of a resident region
    wire [SETW-1:0] wd    = (state == S_LOOK) ? (keep ? rdata : wdata) : (state == S_FWR) ? fdata
                                                      : {ORDER_INIT, {(NW*WAYW){1'b0}}};
    always @(posedge clk) if (we) ram[waddr] <= wd;

    // ---------------- control ----------------
    always @(posedge clk) begin
        done <= 1'b0;
        case (state)
            S_IDLE: begin
                busy <= 1'b0;
                if (clr) begin
                    state <= S_CLR; clr_addr <= 0; busy <= 1'b1;
                end else if (flush) begin
                    state <= S_FRD; fl_addr <= 0; fl_pid <= flush_pid; flushed <= 0; busy <= 1'b1;
                end else if (req) begin
                    l_set <= req_set; l_pid <= req_pid; l_region <= req_region; l_sub <= req_sub; l_op <= req_op;
                    state <= S_LOOK; busy <= 1'b1;
                end
            end
            S_LOOK: begin
                hit         <= (l_op == 2'd0) ? c_hit : any;   // probe / prime: hit = region resident
                subfill     <= c_sub;
                evict_valid <= c_ev;
                evict_cross <= c_cross;
                evict_pid   <= way[victim][44:43];
                done        <= 1'b1;
                busy        <= 1'b0;
                state       <= S_IDLE;
            end
            S_FRD: state <= S_FWR;                     // set fl_addr being read
            S_FWR: begin                               // drop the tenant's ways, write back
                flushed <= flushed + fcount;
                fl_addr <= fl_addr + 1'b1;
                if (fl_addr == 8'd255) begin state <= S_IDLE; done <= 1'b1; busy <= 1'b0; end
                else state <= S_FRD;
            end
            default: begin // S_CLR: one set per cycle
                busy     <= 1'b1;
                clr_addr <= clr ? 8'd0 : clr_addr + 1'b1;
                if (!clr && clr_addr == 8'd255) begin state <= S_IDLE; busy <= 1'b0; end
            end
        endcase
    end
endmodule
