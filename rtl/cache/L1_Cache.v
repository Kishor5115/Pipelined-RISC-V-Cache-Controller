`ifndef L1_CACHE_V
`define L1_CACHE_V
// =============================================================================
// L1_Cache.v — Parameterized Direct-Mapped L1 Cache
// =============================================================================
// - Configurable as Read-Only (I-Cache) or Read/Write (D-Cache)
// - 16-byte (4-word) cache lines for spatial locality
// - Dirty bit write-back policy (D-Cache only)
// - FSM: IDLE → WRITE_BACK → ALLOCATE
// - Req/Ready handshake to L2
// =============================================================================

module L1_Cache #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter LINE_SIZE  = 4,     // Words per cache line
    parameter NUM_LINES  = 64,    // Number of cache lines
    parameter READ_ONLY  = 0      // 1 = I-Cache (no writes, no dirty bits)
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // ---- CPU Interface ----
    input  wire [ADDR_WIDTH-1:0]   cpu_addr,
    input  wire [DATA_WIDTH-1:0]   cpu_wdata,
    input  wire                    cpu_we,        // Write enable (tied 0 for I-Cache)
    input  wire                    cpu_req,       // CPU requesting access
    output wire [DATA_WIDTH-1:0]   cpu_rdata,     // Read data output
    output wire                    cpu_stall,     // 1 = pipeline must stall

    // ---- L2 Interface (Downstream) ----
    output reg                     l2_req,
    output reg                     l2_we,         // 1 = writeback, 0 = fill request
    output reg  [ADDR_WIDTH-1:0]   l2_addr,
    output reg  [LINE_SIZE*DATA_WIDTH-1:0] l2_wdata,
    input  wire [LINE_SIZE*DATA_WIDTH-1:0] l2_rdata,
    input  wire                    l2_ready
);

    // =========================================================================
    // Local Parameters
    // =========================================================================
    localparam LINE_WIDTH  = LINE_SIZE * DATA_WIDTH;           // 128 bits
    localparam OFFSET_BITS = 2;                                // Byte offset (unused for word access)
    localparam WORD_BITS   = $clog2(LINE_SIZE);                // 2 bits
    localparam INDEX_BITS  = $clog2(NUM_LINES);                // 6 bits
    localparam TAG_BITS    = ADDR_WIDTH - INDEX_BITS - WORD_BITS - OFFSET_BITS; // 22 bits

    // =========================================================================
    // FSM State Encoding
    // =========================================================================
    localparam [1:0] S_IDLE       = 2'b00;
    localparam [1:0] S_WRITE_BACK = 2'b01;
    localparam [1:0] S_ALLOCATE   = 2'b10;

    reg [1:0] state;

    // =========================================================================
    // SRAM Arrays
    // =========================================================================
    reg [LINE_WIDTH-1:0]  data_sram  [0:NUM_LINES-1];
    reg [TAG_BITS-1:0]    tag_sram   [0:NUM_LINES-1];
    reg                   valid_sram [0:NUM_LINES-1];
    reg                   dirty_sram [0:NUM_LINES-1];

    // =========================================================================
    // Address Decomposition (Combinational)
    // =========================================================================
    wire [WORD_BITS-1:0]   word_offset = cpu_addr[OFFSET_BITS +: WORD_BITS];
    wire [INDEX_BITS-1:0]  index       = cpu_addr[OFFSET_BITS + WORD_BITS +: INDEX_BITS];
    wire [TAG_BITS-1:0]    tag         = cpu_addr[ADDR_WIDTH-1 -: TAG_BITS];

    // =========================================================================
    // Hit Detection (Combinational — enables 1-cycle hit in IDLE)
    // =========================================================================
    wire tag_match = (tag_sram[index] == tag);
    wire hit       = valid_sram[index] && tag_match;
    wire is_dirty  = (READ_ONLY) ? 1'b0 : dirty_sram[index];

    // =========================================================================
    // Data Output — select word from cache line (combinational)
    // =========================================================================
    reg [DATA_WIDTH-1:0] rdata_mux;
    integer wi;
    always @(*) 
    begin
        rdata_mux = {DATA_WIDTH{1'b0}};
        for (wi = 0; wi < LINE_SIZE; wi = wi + 1) 
        begin
            if (word_offset == wi[WORD_BITS-1:0])
                rdata_mux = data_sram[index][wi*DATA_WIDTH +: DATA_WIDTH];
        end
    end
    assign cpu_rdata = rdata_mux;

    // =========================================================================
    // Stall Signal
    // In IDLE: stall if there's a request and it's a miss
    // In other states: always stall
    // =========================================================================
    assign cpu_stall = (state != S_IDLE) || (cpu_req && !hit);

    // =========================================================================
    // Latched Request (captured on miss, held during miss handling)
    // =========================================================================
    reg [INDEX_BITS-1:0]  latched_index;
    reg [TAG_BITS-1:0]    latched_tag;
    reg [WORD_BITS-1:0]   latched_word_offset;
    reg [DATA_WIDTH-1:0]  latched_wdata;
    reg                   latched_we;

    // Eviction address: reconstruct from stored tag/index
    wire [ADDR_WIDTH-1:0] evict_addr = {tag_sram[latched_index], latched_index,
                                        {WORD_BITS{1'b0}}, {OFFSET_BITS{1'b0}}};

    // Miss (fill) address: line-aligned
    wire [ADDR_WIDTH-1:0] miss_addr  = {latched_tag, latched_index,
                                        {WORD_BITS{1'b0}}, {OFFSET_BITS{1'b0}}};

    // =========================================================================
    // Reset helpers
    // =========================================================================
    integer init_i;

    // =========================================================================
    // FSM — Main Cache Controller Logic
    // =========================================================================
    always @(posedge clk or negedge rst_n) 
    begin
        if (!rst_n) 
        begin
            state    <= S_IDLE;
            l2_req   <= 1'b0;
            l2_we    <= 1'b0;
            l2_addr  <= {ADDR_WIDTH{1'b0}};
            l2_wdata <= {LINE_WIDTH{1'b0}};
            latched_index       <= {INDEX_BITS{1'b0}};
            latched_tag         <= {TAG_BITS{1'b0}};
            latched_word_offset <= {WORD_BITS{1'b0}};
            latched_wdata       <= {DATA_WIDTH{1'b0}};
            latched_we          <= 1'b0;
            for (init_i = 0; init_i < NUM_LINES; init_i = init_i + 1) begin
                data_sram[init_i]  <= {LINE_WIDTH{1'b0}};
                tag_sram[init_i]   <= {TAG_BITS{1'b0}};
                valid_sram[init_i] <= 1'b0;
                dirty_sram[init_i] <= 1'b0;
            end
        end
        else 
        begin
            case (state)

                // =============================================================
                // IDLE — Combinational hit check, 1-cycle hit path
                // =============================================================
                S_IDLE: begin
                    l2_req <= 1'b0;

                    if (cpu_req) 
                    begin
                        if (hit) 
                        begin
                            // --- HIT ---
                            // Read hit: cpu_rdata driven combinationally above
                            // Write hit (D-Cache only):
                            if (cpu_we && !READ_ONLY) 
                            begin
                                data_sram[index][word_offset*DATA_WIDTH +: DATA_WIDTH] <= cpu_wdata;
                                dirty_sram[index] <= 1'b1;
                            end
                            // Stay in IDLE (no stall)
                        end
                        else begin
                            // --- MISS — Latch request, begin miss handling ---
                            latched_index       <= index;
                            latched_tag         <= tag;
                            latched_word_offset <= word_offset;
                            latched_wdata       <= cpu_wdata;
                            latched_we          <= cpu_we && !READ_ONLY;

                            if (valid_sram[index] && is_dirty) 
                            begin
                                // Dirty eviction needed → WRITE_BACK
                                state    <= S_WRITE_BACK;
                                l2_req   <= 1'b1;
                                l2_we    <= 1'b1;
                                l2_addr  <= {tag_sram[index], index,
                                             {WORD_BITS{1'b0}}, {OFFSET_BITS{1'b0}}};
                                l2_wdata <= data_sram[index];
                            end
                            else 
                            begin
                                // Clean miss → ALLOCATE directly
                                state    <= S_ALLOCATE;
                                l2_req   <= 1'b1;
                                l2_we    <= 1'b0;
                                l2_addr  <= {tag, index,
                                             {WORD_BITS{1'b0}}, {OFFSET_BITS{1'b0}}};
                            end
                        end
                    end
                end

                // =============================================================
                // WRITE_BACK — Send dirty line to L2, wait for acknowledgement
                // =============================================================
                S_WRITE_BACK: begin
                    if (l2_ready) 
                    begin
                        // Writeback accepted, now fetch the new line
                        state    <= S_ALLOCATE;
                        l2_req   <= 1'b1;
                        l2_we    <= 1'b0;
                        l2_addr  <= miss_addr;
                        l2_wdata <= {LINE_WIDTH{1'b0}};
                    end
                    // else: hold l2_req high, wait
                end

                // =============================================================
                // ALLOCATE — Fetch new line from L2, wait for fill data
                // =============================================================
                S_ALLOCATE: begin
                    if (l2_ready) 
                    begin
                        // Fill the cache line with data from L2
                        data_sram[latched_index]  <= l2_rdata;
                        tag_sram[latched_index]   <= latched_tag;
                        valid_sram[latched_index] <= 1'b1;

                        // Handle pending write (write-allocate for D-Cache)
                        if (latched_we) 
                        begin
                            data_sram[latched_index][latched_word_offset*DATA_WIDTH +: DATA_WIDTH] <= latched_wdata;
                            dirty_sram[latched_index] <= 1'b1;
                        end
                        else 
                        begin
                            dirty_sram[latched_index] <= 1'b0;
                        end

                        // Return to IDLE — next cycle the pipeline re-issues
                        state  <= S_IDLE;
                        l2_req <= 1'b0;
                    end
                    // else: hold l2_req high, wait
                end

                default: begin
                    state  <= S_IDLE;
                    l2_req <= 1'b0;
                end

            endcase
        end
    end

endmodule
`endif
