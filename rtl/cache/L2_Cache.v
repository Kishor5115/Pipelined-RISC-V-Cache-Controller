`ifndef L2_CACHE_V
`define L2_CACHE_V
// =============================================================================
// L2_Cache.v — 4-Way Set-Associative Unified L2 Cache
// =============================================================================
// - Dual upstream ports: I-Cache (Port A) and D-Cache (Port B)
// - D-Cache has priority in arbitration
// - LRU replacement policy (true 2-bit per way)
// - Dirty bit write-back to Main Memory via AXI4-Lite Master
// - 128 sets × 4 ways × 16 bytes/line = 8 KB
// - Configurable access latency (default 3 cycles)
// =============================================================================

module L2_Cache #(
    parameter ADDR_WIDTH  = 32,
    parameter DATA_WIDTH  = 32,
    parameter LINE_SIZE   = 4,      // Words per line
    parameter LINE_WIDTH  = LINE_SIZE * DATA_WIDTH,
    parameter NUM_SETS    = 128,    // Number of sets
    parameter NUM_WAYS    = 4,      // Associativity
    parameter L2_LATENCY  = 3       // Tag lookup latency in cycles
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // ---- L1 I-Cache Interface (Upstream, Port A) ----
    input  wire                    ic_req,
    input  wire                    ic_we,
    input  wire [ADDR_WIDTH-1:0]   ic_addr,
    input  wire [LINE_WIDTH-1:0]   ic_wdata,
    output reg  [LINE_WIDTH-1:0]   ic_rdata,
    output reg                     ic_ready,

    // ---- L1 D-Cache Interface (Upstream, Port B) ----
    input  wire                    dc_req,
    input  wire                    dc_we,
    input  wire [ADDR_WIDTH-1:0]   dc_addr,
    input  wire [LINE_WIDTH-1:0]   dc_wdata,
    output reg  [LINE_WIDTH-1:0]   dc_rdata,
    output reg                     dc_ready,

    // ---- AXI4-Lite Master Interface (Downstream to Main Memory) ----
    // Write Address Channel
    output reg  [ADDR_WIDTH-1:0]   M_AXI_AWADDR,
    output reg                     M_AXI_AWVALID,
    input  wire                    M_AXI_AWREADY,
    // Write Data Channel
    output reg  [LINE_WIDTH-1:0]   M_AXI_WDATA,
    output reg  [LINE_SIZE*4-1:0]  M_AXI_WSTRB,
    output reg                     M_AXI_WVALID,
    input  wire                    M_AXI_WREADY,
    // Write Response Channel
    input  wire [1:0]              M_AXI_BRESP,
    input  wire                    M_AXI_BVALID,
    output reg                     M_AXI_BREADY,
    // Read Address Channel
    output reg  [ADDR_WIDTH-1:0]   M_AXI_ARADDR,
    output reg                     M_AXI_ARVALID,
    input  wire                    M_AXI_ARREADY,
    // Read Data Channel
    input  wire [LINE_WIDTH-1:0]   M_AXI_RDATA,
    input  wire [1:0]              M_AXI_RRESP,
    input  wire                    M_AXI_RVALID,
    output reg                     M_AXI_RREADY
);

    // =========================================================================
    // Local Parameters
    // =========================================================================
    localparam OFFSET_BITS = 2;
    localparam WORD_BITS   = $clog2(LINE_SIZE);                                    // 2
    localparam INDEX_BITS  = $clog2(NUM_SETS);                                     // 7
    localparam TAG_BITS    = ADDR_WIDTH - INDEX_BITS - WORD_BITS - OFFSET_BITS;    // 21
    localparam WAY_BITS    = $clog2(NUM_WAYS);                                     // 2

    // =========================================================================
    // FSM State Encoding
    // =========================================================================
    localparam [3:0] S_IDLE       = 4'b0000;
    localparam [3:0] S_LOOKUP     = 4'b0001;
    localparam [3:0] S_WB_ADDR    = 4'b0010;  // AXI write address phase
    localparam [3:0] S_WB_DATA    = 4'b0011;  // AXI write data phase
    localparam [3:0] S_WB_RESP    = 4'b0100;  // AXI write response phase
    localparam [3:0] S_ALLOC_ADDR = 4'b0101;  // AXI read address phase
    localparam [3:0] S_ALLOC_DATA = 4'b0110;  // AXI read data phase
    localparam [3:0] S_RESPOND    = 4'b0111;

    reg [3:0] state;

    // =========================================================================
    // SRAM Arrays (per-way, flattened)
    // =========================================================================
    reg [LINE_WIDTH-1:0]  data_sram  [0:NUM_SETS-1][0:NUM_WAYS-1];
    reg [TAG_BITS-1:0]    tag_sram   [0:NUM_SETS-1][0:NUM_WAYS-1];
    reg                   valid_sram [0:NUM_SETS-1][0:NUM_WAYS-1];
    reg                   dirty_sram [0:NUM_SETS-1][0:NUM_WAYS-1];

    // LRU: 2-bit counter per way per set (0 = LRU victim, 3 = MRU)
    reg [WAY_BITS-1:0]    lru_cnt    [0:NUM_SETS-1][0:NUM_WAYS-1];

    // =========================================================================
    // Latched Request
    // =========================================================================
    reg                   req_source;    // 0 = I-Cache, 1 = D-Cache
    reg                   req_we;
    reg [ADDR_WIDTH-1:0]  req_addr;
    reg [LINE_WIDTH-1:0]  req_wdata;
    reg [INDEX_BITS-1:0]  req_index;
    reg [TAG_BITS-1:0]    req_tag;

    // Lookup counter
    reg [$clog2(L2_LATENCY):0] lookup_cnt;

    // Hit detection results
    reg                   found_hit;
    reg [WAY_BITS-1:0]    hit_way;
    reg [WAY_BITS-1:0]    lru_victim;

    // Fill data buffer
    reg [LINE_WIDTH-1:0]  fill_data;

    // =========================================================================
    // Address Decomposition Helper (combinational)
    // =========================================================================
    function [INDEX_BITS-1:0] get_index;
        input [ADDR_WIDTH-1:0] addr;
        get_index = addr[OFFSET_BITS + WORD_BITS +: INDEX_BITS];
    endfunction

    function [TAG_BITS-1:0] get_tag;
        input [ADDR_WIDTH-1:0] addr;
        get_tag = addr[ADDR_WIDTH-1 -: TAG_BITS];
    endfunction

    // =========================================================================
    // Reset helpers
    // =========================================================================
    integer init_s, init_w;

    // =========================================================================
    // LRU Update Task — call on every access (hit or fill)
    // =========================================================================
    task update_lru;
        input [INDEX_BITS-1:0] set;
        input [WAY_BITS-1:0]   accessed_way;
        integer lru_i;
        reg [WAY_BITS-1:0] old_val;
        begin
            old_val = lru_cnt[set][accessed_way];
            for (lru_i = 0; lru_i < NUM_WAYS; lru_i = lru_i + 1) begin
                if (lru_cnt[set][lru_i] > old_val)
                    lru_cnt[set][lru_i] = lru_cnt[set][lru_i] - 1;
            end
            lru_cnt[set][accessed_way] = NUM_WAYS - 1; // MRU
        end
    endtask

    // =========================================================================
    // Find LRU Victim (combinational helper)
    // =========================================================================
    task find_lru_victim;
        input  [INDEX_BITS-1:0] set;
        output [WAY_BITS-1:0]   victim;
        integer fi;
        begin
            victim = 0;
            for (fi = 0; fi < NUM_WAYS; fi = fi + 1) begin
                // Also prefer invalid ways first
                if (!valid_sram[set][fi]) begin
                    victim = fi[WAY_BITS-1:0];
                end
            end
            // If all valid, find LRU=0
            if (valid_sram[set][0] && valid_sram[set][1] &&
                valid_sram[set][2] && valid_sram[set][3]) begin
                for (fi = 0; fi < NUM_WAYS; fi = fi + 1) begin
                    if (lru_cnt[set][fi] == 0)
                        victim = fi[WAY_BITS-1:0];
                end
            end
        end
    endtask

    // =========================================================================
    // Tag Comparison Task
    // =========================================================================
    task do_tag_compare;
        input  [INDEX_BITS-1:0] set;
        input  [TAG_BITS-1:0]   comp_tag;
        output                  is_hit;
        output [WAY_BITS-1:0]   which_way;
        integer ti;
        begin
            is_hit    = 1'b0;
            which_way = 0;
            for (ti = 0; ti < NUM_WAYS; ti = ti + 1) begin
                if (valid_sram[set][ti] && tag_sram[set][ti] == comp_tag) begin
                    is_hit    = 1'b1;
                    which_way = ti[WAY_BITS-1:0];
                end
            end
        end
    endtask

    // =========================================================================
    // FSM — Main L2 Controller Logic with AXI4-Lite Master
    // =========================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state      <= S_IDLE;
            ic_ready   <= 1'b0;
            dc_ready   <= 1'b0;
            lookup_cnt <= 0;
            found_hit  <= 1'b0;
            hit_way    <= {WAY_BITS{1'b0}};
            lru_victim <= {WAY_BITS{1'b0}};
            req_source <= 1'b0;
            req_we     <= 1'b0;
            req_addr   <= {ADDR_WIDTH{1'b0}};
            req_wdata  <= {LINE_WIDTH{1'b0}};
            req_index  <= {INDEX_BITS{1'b0}};
            req_tag    <= {TAG_BITS{1'b0}};
            ic_rdata   <= {LINE_WIDTH{1'b0}};
            dc_rdata   <= {LINE_WIDTH{1'b0}};
            fill_data  <= {LINE_WIDTH{1'b0}};
            // AXI reset
            M_AXI_AWVALID <= 1'b0;
            M_AXI_WVALID  <= 1'b0;
            M_AXI_BREADY  <= 1'b0;
            M_AXI_ARVALID <= 1'b0;
            M_AXI_RREADY  <= 1'b0;
            M_AXI_AWADDR  <= {ADDR_WIDTH{1'b0}};
            M_AXI_WDATA   <= {LINE_WIDTH{1'b0}};
            M_AXI_WSTRB   <= {LINE_SIZE*4{1'b0}};
            M_AXI_ARADDR  <= {ADDR_WIDTH{1'b0}};

            for (init_s = 0; init_s < NUM_SETS; init_s = init_s + 1) begin
                for (init_w = 0; init_w < NUM_WAYS; init_w = init_w + 1) begin
                    data_sram[init_s][init_w]  <= {LINE_WIDTH{1'b0}};
                    tag_sram[init_s][init_w]   <= {TAG_BITS{1'b0}};
                    valid_sram[init_s][init_w] <= 1'b0;
                    dirty_sram[init_s][init_w] <= 1'b0;
                    lru_cnt[init_s][init_w]    <= init_w[WAY_BITS-1:0];
                end
            end
        end
        else begin
            // Default: deassert ready signals (pulse for 1 cycle)
            ic_ready <= 1'b0;
            dc_ready <= 1'b0;

            case (state)

                // =============================================================
                // IDLE — Arbitrate between I-Cache and D-Cache requests
                // =============================================================
                S_IDLE: begin
                    M_AXI_AWVALID <= 1'b0;
                    M_AXI_WVALID  <= 1'b0;
                    M_AXI_ARVALID <= 1'b0;
                    M_AXI_BREADY  <= 1'b0;
                    M_AXI_RREADY  <= 1'b0;

                    if (dc_req) begin
                        // D-Cache has priority
                        req_source <= 1'b1;
                        req_we     <= dc_we;
                        req_addr   <= dc_addr;
                        req_wdata  <= dc_wdata;
                        req_index  <= get_index(dc_addr);
                        req_tag    <= get_tag(dc_addr);
                        state      <= S_LOOKUP;
                        lookup_cnt <= 0;
                    end
                    else if (ic_req) begin
                        req_source <= 1'b0;
                        req_we     <= ic_we;
                        req_addr   <= ic_addr;
                        req_wdata  <= ic_wdata;
                        req_index  <= get_index(ic_addr);
                        req_tag    <= get_tag(ic_addr);
                        state      <= S_LOOKUP;
                        lookup_cnt <= 0;
                    end
                end

                // =============================================================
                // LOOKUP — Simulate L2 access latency, then check tags
                // =============================================================
                S_LOOKUP: begin
                    if (lookup_cnt < L2_LATENCY - 1) begin
                        lookup_cnt <= lookup_cnt + 1;
                    end
                    else begin
                        // Latency elapsed — perform tag comparison
                        do_tag_compare(req_index, req_tag, found_hit, hit_way);
                        find_lru_victim(req_index, lru_victim);

                        if (found_hit) begin
                            // --- L2 HIT ---
                            if (req_we) begin
                                // Write (L1 writeback): update data, mark dirty
                                data_sram[req_index][hit_way]  <= req_wdata;
                                dirty_sram[req_index][hit_way] <= 1'b1;
                            end
                            // Update LRU
                            update_lru(req_index, hit_way);

                            // Respond to requester
                            state <= S_RESPOND;
                            fill_data <= data_sram[req_index][hit_way];
                        end
                        else begin
                            // --- L2 MISS ---
                            if (valid_sram[req_index][lru_victim] &&
                                dirty_sram[req_index][lru_victim]) begin
                                // Dirty victim → write back via AXI4-Lite
                                state         <= S_WB_ADDR;
                                M_AXI_AWADDR  <= {tag_sram[req_index][lru_victim],
                                                  req_index,
                                                  {WORD_BITS{1'b0}}, {OFFSET_BITS{1'b0}}};
                                M_AXI_AWVALID <= 1'b1;
                                // Pre-load write data
                                M_AXI_WDATA   <= data_sram[req_index][lru_victim];
                                M_AXI_WSTRB   <= {(LINE_SIZE*4){1'b1}};
                            end
                            else begin
                                // Clean victim → allocate directly via AXI4-Lite read
                                state         <= S_ALLOC_ADDR;
                                M_AXI_ARADDR  <= req_addr;
                                M_AXI_ARVALID <= 1'b1;
                            end
                        end
                    end
                end

                // =============================================================
                // WB_ADDR — AXI Write Address phase
                // =============================================================
                S_WB_ADDR: begin
                    if (M_AXI_AWREADY) begin
                        M_AXI_AWVALID <= 1'b0;
                        // Move to write data phase
                        M_AXI_WVALID  <= 1'b1;
                        state         <= S_WB_DATA;
                    end
                end

                // =============================================================
                // WB_DATA — AXI Write Data phase
                // =============================================================
                S_WB_DATA: begin
                    if (M_AXI_WREADY) begin
                        M_AXI_WVALID <= 1'b0;
                        // Wait for write response
                        M_AXI_BREADY <= 1'b1;
                        state        <= S_WB_RESP;
                    end
                end

                // =============================================================
                // WB_RESP — AXI Write Response phase, then allocate
                // =============================================================
                S_WB_RESP: begin
                    if (M_AXI_BVALID) begin
                        M_AXI_BREADY  <= 1'b0;
                        // Writeback complete, now fetch new line via AXI read
                        M_AXI_ARADDR  <= req_addr;
                        M_AXI_ARVALID <= 1'b1;
                        state         <= S_ALLOC_ADDR;
                    end
                end

                // =============================================================
                // ALLOC_ADDR — AXI Read Address phase
                // =============================================================
                S_ALLOC_ADDR: begin
                    if (M_AXI_ARREADY) begin
                        M_AXI_ARVALID <= 1'b0;
                        M_AXI_RREADY  <= 1'b1;
                        state         <= S_ALLOC_DATA;
                    end
                end

                // =============================================================
                // ALLOC_DATA — AXI Read Data phase
                // =============================================================
                S_ALLOC_DATA: begin
                    if (M_AXI_RVALID) begin
                        M_AXI_RREADY <= 1'b0;

                        // Fill L2 cache with data from memory
                        if (req_we) begin
                            // L1 writeback that missed L2: store L1's data
                            data_sram[req_index][lru_victim]  <= req_wdata;
                            dirty_sram[req_index][lru_victim] <= 1'b1;
                            fill_data <= req_wdata;
                        end
                        else begin
                            // Read miss: store memory data
                            data_sram[req_index][lru_victim]  <= M_AXI_RDATA;
                            dirty_sram[req_index][lru_victim] <= 1'b0;
                            fill_data <= M_AXI_RDATA;
                        end
                        tag_sram[req_index][lru_victim]   <= req_tag;
                        valid_sram[req_index][lru_victim] <= 1'b1;

                        // Update LRU
                        update_lru(req_index, lru_victim);

                        state <= S_RESPOND;
                    end
                end

                // =============================================================
                // RESPOND — Drive ready + data back to requesting L1
                // =============================================================
                S_RESPOND: begin
                    if (req_source) begin
                        dc_ready <= 1'b1;
                        dc_rdata <= fill_data;
                    end
                    else begin
                        ic_ready <= 1'b1;
                        ic_rdata <= fill_data;
                    end
                    state <= S_IDLE;
                end

                default: begin
                    state <= S_IDLE;
                end

            endcase
        end
    end

endmodule
`endif
