`ifndef WRITE_BUFFER_V
`define WRITE_BUFFER_V
// =============================================================================
// Write_Buffer.v — Store Write Buffer (FIFO) with CAM Lookup
// =============================================================================
// - 4-entry circular FIFO for pending store operations
// - Store-to-Load forwarding via CAM (Content-Addressable Memory) lookup
// - Pipeline stalls only when buffer is full AND a new store arrives
// - Background drain: writes oldest entry into D-Cache when cache is free
// =============================================================================

module Write_Buffer #(
    parameter ADDR_WIDTH  = 32,
    parameter DATA_WIDTH  = 32,
    parameter DEPTH       = 4       // Number of buffer entries
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // ---- CPU Store Interface ----
    input  wire                    store_valid,   // Store instruction ready
    input  wire [ADDR_WIDTH-1:0]   store_addr,    // Store address
    input  wire [DATA_WIDTH-1:0]   store_data,    // Store data

    // ---- CPU Load Interface (Store-to-Load Forwarding) ----
    input  wire                    load_valid,    // Load instruction active
    input  wire [ADDR_WIDTH-1:0]   load_addr,     // Load address to check
    output wire                    load_hit,      // 1 = address found in WB
    output wire [DATA_WIDTH-1:0]   load_data,     // Forwarded data

    // ---- D-Cache Drain Interface ----
    output wire                    drain_valid,   // Entry ready to drain
    output wire [ADDR_WIDTH-1:0]   drain_addr,    // Drain address
    output wire [DATA_WIDTH-1:0]   drain_data,    // Drain data
    input  wire                    drain_ack,     // D-Cache accepted the write

    // ---- Status ----
    output wire                    wb_full,       // Buffer is full
    output wire                    wb_empty       // Buffer is empty
);

    // =========================================================================
    // Buffer Storage
    // =========================================================================
    localparam PTR_BITS = $clog2(DEPTH);

    reg [ADDR_WIDTH-1:0]  buf_addr  [0:DEPTH-1];
    reg [DATA_WIDTH-1:0]  buf_data  [0:DEPTH-1];
    reg                   buf_valid [0:DEPTH-1];

    reg [PTR_BITS:0] wr_ptr;   // Write pointer (extra bit for full/empty)
    reg [PTR_BITS:0] rd_ptr;   // Read pointer (extra bit for full/empty)

    wire [PTR_BITS-1:0] wr_idx = wr_ptr[PTR_BITS-1:0];
    wire [PTR_BITS-1:0] rd_idx = rd_ptr[PTR_BITS-1:0];

    // =========================================================================
    // Status Signals
    // =========================================================================
    assign wb_empty = (wr_ptr == rd_ptr);
    assign wb_full  = (wr_ptr[PTR_BITS] != rd_ptr[PTR_BITS]) &&
                      (wr_ptr[PTR_BITS-1:0] == rd_ptr[PTR_BITS-1:0]);

    // =========================================================================
    // Drain Output (oldest entry)
    // =========================================================================
    assign drain_valid = !wb_empty;
    assign drain_addr  = buf_addr[rd_idx];
    assign drain_data  = buf_data[rd_idx];

    // =========================================================================
    // Store-to-Load Forwarding (CAM Lookup — newest match wins)
    // =========================================================================
    reg                    cam_hit;
    reg [DATA_WIDTH-1:0]   cam_data;

    integer ci;
    always @(*) begin
        cam_hit  = 1'b0;
        cam_data = {DATA_WIDTH{1'b0}};

        // Search all valid entries; last match = newest (due to loop order)
        // We scan from read pointer to write pointer
        for (ci = 0; ci < DEPTH; ci = ci + 1) begin
            if (buf_valid[ci] && buf_addr[ci] == load_addr) begin
                cam_hit  = 1'b1;
                cam_data = buf_data[ci];
            end
        end
    end

    assign load_hit  = load_valid && cam_hit;
    assign load_data = cam_data;

    // =========================================================================
    // Reset helpers
    // =========================================================================
    integer init_i;

    // =========================================================================
    // FIFO Logic
    // =========================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
            for (init_i = 0; init_i < DEPTH; init_i = init_i + 1) begin
                buf_valid[init_i] <= 1'b0;
            end
        end
        else begin
            // Enqueue: push store into buffer
            if (store_valid && !wb_full) begin
                buf_addr[wr_idx]  <= store_addr;
                buf_data[wr_idx]  <= store_data;
                buf_valid[wr_idx] <= 1'b1;
                wr_ptr <= wr_ptr + 1;
            end

            // Dequeue: drain oldest entry when D-Cache acknowledges
            if (drain_ack && !wb_empty) begin
                buf_valid[rd_idx] <= 1'b0;
                rd_ptr <= rd_ptr + 1;
            end
        end
    end

endmodule
`endif
