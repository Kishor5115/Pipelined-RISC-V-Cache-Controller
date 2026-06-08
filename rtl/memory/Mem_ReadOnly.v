`ifndef MEM_READONLY_V
`define MEM_READONLY_V
// =============================================================================
// Mem_ReadOnly.v — Read-only, no-cache memory interface with AXI4-Lite
// =============================================================================
// - Converts word requests into line-based AXI4-Lite read transactions
// - Buffers last fetched line to avoid re-fetching same line
// - Stalls pipeline until AXI read completes on line miss
// - Used in USE_CACHE=0 mode for direct memory access
// =============================================================================

module Mem_ReadOnly #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter LINE_SIZE  = 4
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // ---- CPU Interface ----
    input  wire                    cpu_req,
    input  wire [ADDR_WIDTH-1:0]   cpu_addr,
    output wire [DATA_WIDTH-1:0]   cpu_rdata,
    output wire                    cpu_stall,

    // ---- AXI4-Lite Master Interface (Read-Only) ----
    output reg  [ADDR_WIDTH-1:0]   M_AXI_ARADDR,
    output reg                     M_AXI_ARVALID,
    input  wire                    M_AXI_ARREADY,
    input  wire [LINE_SIZE*DATA_WIDTH-1:0] M_AXI_RDATA,
    input  wire [1:0]              M_AXI_RRESP,
    input  wire                    M_AXI_RVALID,
    output reg                     M_AXI_RREADY
);

    localparam LINE_WIDTH  = LINE_SIZE * DATA_WIDTH;
    localparam OFFSET_BITS = 2;
    localparam WORD_BITS   = $clog2(LINE_SIZE);
    localparam LINE_ADDR_BITS = ADDR_WIDTH - OFFSET_BITS - WORD_BITS;

    localparam [1:0] S_IDLE     = 2'b00;
    localparam [1:0] S_AR_PHASE = 2'b01;
    localparam [1:0] S_R_PHASE  = 2'b10;

    reg [1:0] state;

    // Line buffer: caches the last fetched line
    reg [LINE_WIDTH-1:0]           line_data;
    reg [LINE_ADDR_BITS-1:0]       line_tag;      // Line-aligned address tag
    reg                            line_valid;     // Is buffer valid?

    // Current request address decomposition
    wire [WORD_BITS-1:0]       word_offset = cpu_addr[OFFSET_BITS +: WORD_BITS];
    wire [LINE_ADDR_BITS-1:0]  req_line_tag = cpu_addr[ADDR_WIDTH-1 : OFFSET_BITS + WORD_BITS];

    // Line hit detection
    wire line_hit = line_valid && (line_tag == req_line_tag);

    // Line-aligned address for AXI
    wire [ADDR_WIDTH-1:0] line_addr = {req_line_tag, {(OFFSET_BITS + WORD_BITS){1'b0}}};

    // Select word from buffered line
    reg [DATA_WIDTH-1:0] rdata_mux;
    reg [LINE_WIDTH-1:0] active_line;
    integer wi;
    always @(*) begin
        active_line = (state == S_R_PHASE && M_AXI_RVALID) ? M_AXI_RDATA : line_data;
        rdata_mux = {DATA_WIDTH{1'b0}};
        for (wi = 0; wi < LINE_SIZE; wi = wi + 1) begin
            if (word_offset == wi[WORD_BITS-1:0])
                rdata_mux = active_line[wi*DATA_WIDTH +: DATA_WIDTH];
        end
    end
    assign cpu_rdata = rdata_mux;

    // Stall logic:
    // - In IDLE: stall only if there's a request AND no line buffer hit
    // - In AR/R phases: always stall (waiting for memory)
    assign cpu_stall = (state == S_IDLE) ? (cpu_req && !line_hit) :
                       1'b1;

    // Latched word offset for R phase
    reg [WORD_BITS-1:0] latched_word_offset;
    reg [LINE_ADDR_BITS-1:0] latched_line_tag;

    // Reset logic initializes state and buffers.

    // FSM
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= S_IDLE;
            M_AXI_ARVALID <= 1'b0;
            M_AXI_RREADY  <= 1'b0;
            M_AXI_ARADDR  <= {ADDR_WIDTH{1'b0}};
            line_data     <= {LINE_WIDTH{1'b0}};
            line_tag      <= {LINE_ADDR_BITS{1'b0}};
            line_valid    <= 1'b0;
            latched_word_offset <= {WORD_BITS{1'b0}};
            latched_line_tag <= {LINE_ADDR_BITS{1'b0}};
        end
        else begin
            case (state)
                S_IDLE: begin
                    M_AXI_ARVALID <= 1'b0;
                    M_AXI_RREADY  <= 1'b0;
                    if (cpu_req && !line_hit) begin
                        // Line miss — issue AXI read
                        latched_word_offset <= word_offset;
                        latched_line_tag    <= req_line_tag;
                        M_AXI_ARADDR  <= line_addr;
                        M_AXI_ARVALID <= 1'b1;
                        state         <= S_AR_PHASE;
                    end
                    // If cpu_req && line_hit: no stall, data is served combinationally
                end

                S_AR_PHASE: begin
                    if (M_AXI_ARREADY) begin
                        M_AXI_ARVALID <= 1'b0;
                        M_AXI_RREADY  <= 1'b1;
                        state         <= S_R_PHASE;
                    end
                end

                S_R_PHASE: begin
                    if (M_AXI_RVALID) begin
                        line_data     <= M_AXI_RDATA;
                        line_tag      <= latched_line_tag;
                        line_valid    <= 1'b1;
                        M_AXI_RREADY  <= 1'b0;
                        state         <= S_IDLE;
                    end
                end

                default: begin
                    state         <= S_IDLE;
                    M_AXI_ARVALID <= 1'b0;
                    M_AXI_RREADY  <= 1'b0;
                end
            endcase
        end
    end

endmodule
`endif
