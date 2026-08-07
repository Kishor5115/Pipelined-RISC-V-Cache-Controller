`ifndef L2_CACHE_V
`define L2_CACHE_V
// =============================================================================
// L2_Cache.v — 4-Way Set-Associative Unified L2 Cache
// =============================================================================
// - Dual upstream ports: I-Cache (Port A) and D-Cache (Port B)
// - D-Cache has priority in arbitration
// - LRU replacement policy (true 2-bit per way)
// - Dirty bit write-back to memory via a generic line-memory master port
//   (an external AXI4_Adapter converts this to AXI4-Full bursts)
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

    // ---- Generic Line-Memory Master Port (Downstream) ----
    output reg  [ADDR_WIDTH-1:0]   mem_rd_addr,
    output reg                     mem_rd_en,
    input  wire [LINE_WIDTH-1:0]   mem_rd_data,
    input  wire                    mem_rd_valid,
    output reg  [ADDR_WIDTH-1:0]   mem_wr_addr,
    output reg  [LINE_WIDTH-1:0]   mem_wr_data,
    output reg                     mem_wr_en,
    input  wire                    mem_wr_done
);

    // =========================================================================
    // Local Parameters
    // =========================================================================
    localparam OFFSET_BITS = 2;
    localparam WORD_BITS   = $clog2(LINE_SIZE);
    localparam INDEX_BITS  = $clog2(NUM_SETS);
    localparam TAG_BITS    = ADDR_WIDTH - INDEX_BITS - WORD_BITS - OFFSET_BITS;
    localparam WAY_BITS    = $clog2(NUM_WAYS);

    // =========================================================================
    // FSM State Encoding
    // =========================================================================
    localparam [3:0] S_IDLE       = 4'b0000;
    localparam [3:0] S_LOOKUP     = 4'b0001;
    localparam [3:0] S_WB         = 4'b0010;
    localparam [3:0] S_ALLOC      = 4'b0011;
    localparam [3:0] S_RESPOND    = 4'b0111;

    reg [3:0] state;

    // =========================================================================
    // SRAM Arrays
    // =========================================================================
    reg [LINE_WIDTH-1:0]  data_sram  [0:NUM_SETS-1][0:NUM_WAYS-1];
    reg [TAG_BITS-1:0]    tag_sram   [0:NUM_SETS-1][0:NUM_WAYS-1];
    reg                   valid_sram [0:NUM_SETS-1][0:NUM_WAYS-1];
    reg                   dirty_sram [0:NUM_SETS-1][0:NUM_WAYS-1];
    reg [WAY_BITS-1:0]    lru_cnt    [0:NUM_SETS-1][0:NUM_WAYS-1];

    // =========================================================================
    // Latched Request
    // =========================================================================
    reg                   req_source;
    reg                   req_we;
    reg [ADDR_WIDTH-1:0]  req_addr;
    reg [LINE_WIDTH-1:0]  req_wdata;
    reg [INDEX_BITS-1:0]  req_index;
    reg [TAG_BITS-1:0]    req_tag;
    reg [$clog2(L2_LATENCY):0] lookup_cnt;

    // Hit/victim regs (written only with non-blocking)
    reg                   found_hit;
    reg [WAY_BITS-1:0]    hit_way;
    reg [WAY_BITS-1:0]    lru_victim;
    reg [LINE_WIDTH-1:0]  fill_data;

    // =========================================================================
    // Address Decomposition (combinational)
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
    // Combinational tag compare — produces wires for the FSM to latch
    // =========================================================================
    reg                  comb_hit;
    reg [WAY_BITS-1:0]   comb_hit_way;
    reg [WAY_BITS-1:0]   comb_victim;
    integer ci;

    always @(*) begin
        comb_hit     = 1'b0;
        comb_hit_way = {WAY_BITS{1'b0}};
        for (ci = 0; ci < NUM_WAYS; ci = ci + 1) begin
            if (valid_sram[req_index][ci] && tag_sram[req_index][ci] == req_tag) begin
                comb_hit     = 1'b1;
                comb_hit_way = ci[WAY_BITS-1:0];
            end
        end
    end

    always @(*) begin
        comb_victim = {WAY_BITS{1'b0}};
        // Prefer invalid ways
        for (ci = 0; ci < NUM_WAYS; ci = ci + 1) begin
            if (!valid_sram[req_index][ci])
                comb_victim = ci[WAY_BITS-1:0];
        end
        // If all valid, pick LRU=0
        if (valid_sram[req_index][0] && valid_sram[req_index][1] &&
            valid_sram[req_index][2] && valid_sram[req_index][3]) begin
            for (ci = 0; ci < NUM_WAYS; ci = ci + 1) begin
                if (lru_cnt[req_index][ci] == {WAY_BITS{1'b0}})
                    comb_victim = ci[WAY_BITS-1:0];
            end
        end
    end

    // =========================================================================
    // Reset helpers
    // =========================================================================
    integer init_s, init_w;

    // =========================================================================
    // FSM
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
            mem_rd_en  <= 1'b0;
            mem_wr_en  <= 1'b0;
            mem_rd_addr <= {ADDR_WIDTH{1'b0}};
            mem_wr_addr <= {ADDR_WIDTH{1'b0}};
            mem_wr_data <= {LINE_WIDTH{1'b0}};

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
            ic_ready <= 1'b0;
            dc_ready <= 1'b0;

            case (state)

                S_IDLE: begin
                    mem_rd_en <= 1'b0;
                    mem_wr_en <= 1'b0;

                    if (dc_req) begin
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

                S_LOOKUP: begin
                    if (lookup_cnt < L2_LATENCY - 1) begin
                        lookup_cnt <= lookup_cnt + 1;
                    end
                    else begin
                        // Latch combinational results
                        found_hit  <= comb_hit;
                        hit_way    <= comb_hit_way;
                        lru_victim <= comb_victim;

                        if (comb_hit) begin
                            if (req_we) begin
                                data_sram[req_index][comb_hit_way]  <= req_wdata;
                                dirty_sram[req_index][comb_hit_way] <= 1'b1;
                            end
                            // Update LRU (non-blocking; each way is written at
                            // most once per edge and old_v is captured first, so
                            // this is behavior-identical to the prior blocking
                            // form while keeping all lru_cnt writes NBA-consistent)
                            begin : lru_hit_update
                                reg [WAY_BITS-1:0] old_v;
                                integer li;
                                old_v = lru_cnt[req_index][comb_hit_way];
                                for (li = 0; li < NUM_WAYS; li = li + 1) begin
                                    if (lru_cnt[req_index][li] > old_v)
                                        lru_cnt[req_index][li] <= lru_cnt[req_index][li] - {{(WAY_BITS-1){1'b0}}, 1'b1};
                                end
                                lru_cnt[req_index][comb_hit_way] <= NUM_WAYS[WAY_BITS-1:0] - {{(WAY_BITS-1){1'b0}}, 1'b1};
                            end

                            state <= S_RESPOND;
                            fill_data <= data_sram[req_index][comb_hit_way];
                        end
                        else begin
                            if (valid_sram[req_index][comb_victim] &&
                                dirty_sram[req_index][comb_victim]) begin
                                state       <= S_WB;
                                mem_wr_addr <= {tag_sram[req_index][comb_victim],
                                                req_index,
                                                {WORD_BITS{1'b0}}, {OFFSET_BITS{1'b0}}};
                                mem_wr_data <= data_sram[req_index][comb_victim];
                                mem_wr_en   <= 1'b1;
                            end
                            else begin
                                state       <= S_ALLOC;
                                mem_rd_addr <= req_addr;
                                mem_rd_en   <= 1'b1;
                            end
                        end
                    end
                end

                S_WB: begin
                    if (mem_wr_done) begin
                        mem_wr_en   <= 1'b0;
                        mem_rd_addr <= req_addr;
                        mem_rd_en   <= 1'b1;
                        state       <= S_ALLOC;
                    end
                end

                S_ALLOC: begin
                    if (mem_rd_valid) begin
                        mem_rd_en <= 1'b0;

                        if (req_we) begin
                            data_sram[req_index][lru_victim]  <= req_wdata;
                            dirty_sram[req_index][lru_victim] <= 1'b1;
                            fill_data <= req_wdata;
                        end
                        else begin
                            data_sram[req_index][lru_victim]  <= mem_rd_data;
                            dirty_sram[req_index][lru_victim] <= 1'b0;
                            fill_data <= mem_rd_data;
                        end
                        tag_sram[req_index][lru_victim]   <= req_tag;
                        valid_sram[req_index][lru_victim] <= 1'b1;

                        // Update LRU for alloc (non-blocking; see lru_hit_update)
                        begin : lru_alloc_update
                            reg [WAY_BITS-1:0] old_v;
                            integer li;
                            old_v = lru_cnt[req_index][lru_victim];
                            for (li = 0; li < NUM_WAYS; li = li + 1) begin
                                if (lru_cnt[req_index][li] > old_v)
                                    lru_cnt[req_index][li] <= lru_cnt[req_index][li] - {{(WAY_BITS-1){1'b0}}, 1'b1};
                            end
                            lru_cnt[req_index][lru_victim] <= NUM_WAYS[WAY_BITS-1:0] - {{(WAY_BITS-1){1'b0}}, 1'b1};
                        end

                        state <= S_RESPOND;
                    end
                end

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
