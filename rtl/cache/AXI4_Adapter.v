`ifndef AXI4_ADAPTER_V
`define AXI4_ADAPTER_V
// =============================================================================
// AXI4_Adapter.v — Generic Line-Memory Port → AXI4-Full Master Bridge
// =============================================================================
// Converts a simple single-beat "line memory" request/response handshake
// (used by the L2 cache) into fully AXI4-Full compliant burst transactions.
//
// Because one cache line (LINE_WIDTH bits) is transferred per AXI data beat,
// every transaction is a SINGLE-BEAT INCR burst:
//     AWLEN/ARLEN  = 0            (1 beat)
//     AWSIZE/ARSIZE= clog2(bytes) = 4 for 16-byte (128-bit) lines
//     AWBURST/ARBURST = 2'b01     (INCR)
//     WLAST/RLAST  = 1            (single/last beat)
//
// This keeps the L2 cache completely bus-agnostic: the cache only asserts a
// read/write request on the generic port, and all AXI4 protocol handshaking
// lives here in one reusable module.
// =============================================================================

module AXI4_Adapter #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter LINE_SIZE  = 4,                       // words per line
    parameter LINE_WIDTH = LINE_SIZE * DATA_WIDTH,  // 128
    parameter ID_WIDTH   = 4
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // ---- Generic Line-Memory Port (Upstream, from L2 cache) ----
    // Read channel
    input  wire                    mem_rd_en,    // level, held until mem_rd_valid
    input  wire [ADDR_WIDTH-1:0]   mem_rd_addr,
    output reg  [LINE_WIDTH-1:0]   mem_rd_data,
    output reg                     mem_rd_valid, // 1-cycle pulse: read data ready
    // Write channel
    input  wire                    mem_wr_en,    // level, held until mem_wr_done
    input  wire [ADDR_WIDTH-1:0]   mem_wr_addr,
    input  wire [LINE_WIDTH-1:0]   mem_wr_data,
    output reg                     mem_wr_done,  // 1-cycle pulse: write complete

    // ---- AXI4-Full Master Interface (Downstream, to memory) ----
    // Write Address Channel
    output reg  [ID_WIDTH-1:0]     M_AXI_AWID,
    output reg  [ADDR_WIDTH-1:0]   M_AXI_AWADDR,
    output reg  [7:0]              M_AXI_AWLEN,
    output reg  [2:0]              M_AXI_AWSIZE,
    output reg  [1:0]              M_AXI_AWBURST,
    output reg                     M_AXI_AWVALID,
    input  wire                    M_AXI_AWREADY,
    // Write Data Channel
    output reg  [LINE_WIDTH-1:0]   M_AXI_WDATA,
    output reg  [LINE_SIZE*4-1:0]  M_AXI_WSTRB,
    output reg                     M_AXI_WLAST,
    output reg                     M_AXI_WVALID,
    input  wire                    M_AXI_WREADY,
    // Write Response Channel
    input  wire [ID_WIDTH-1:0]     M_AXI_BID,
    input  wire [1:0]              M_AXI_BRESP,
    input  wire                    M_AXI_BVALID,
    output reg                     M_AXI_BREADY,
    // Read Address Channel
    output reg  [ID_WIDTH-1:0]     M_AXI_ARID,
    output reg  [ADDR_WIDTH-1:0]   M_AXI_ARADDR,
    output reg  [7:0]              M_AXI_ARLEN,
    output reg  [2:0]              M_AXI_ARSIZE,
    output reg  [1:0]              M_AXI_ARBURST,
    output reg                     M_AXI_ARVALID,
    input  wire                    M_AXI_ARREADY,
    // Read Data Channel
    input  wire [ID_WIDTH-1:0]     M_AXI_RID,
    input  wire [LINE_WIDTH-1:0]   M_AXI_RDATA,
    input  wire [1:0]              M_AXI_RRESP,
    input  wire                    M_AXI_RLAST,
    input  wire                    M_AXI_RVALID,
    output reg                     M_AXI_RREADY
);

    // =========================================================================
    // AXI4-Full burst constants for single-beat 128-bit line transfers
    // =========================================================================
    localparam [7:0] BURST_LEN  = 8'd0;                 // 1 beat (LEN+1)
    localparam [2:0] BURST_SIZE = 3'($clog2(LINE_WIDTH/8)); // 16 bytes -> 3'b100 (4)
    localparam [1:0] BURST_INCR = 2'b01;                // INCR

    // =========================================================================
    // FSM State Encoding
    // =========================================================================
    localparam [2:0] S_IDLE     = 3'b000;
    localparam [2:0] S_WR_ADDR  = 3'b001;
    localparam [2:0] S_WR_DATA  = 3'b010;
    localparam [2:0] S_WR_RESP  = 3'b011;
    localparam [2:0] S_WR_ACK   = 3'b100;  // hold done until req deasserts
    localparam [2:0] S_RD_ADDR  = 3'b101;
    localparam [2:0] S_RD_DATA  = 3'b110;
    localparam [2:0] S_RD_ACK   = 3'b111;  // hold valid until req deasserts

    reg [2:0] state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= S_IDLE;
            mem_rd_data   <= {LINE_WIDTH{1'b0}};
            mem_rd_valid  <= 1'b0;
            mem_wr_done   <= 1'b0;
            // AXI write channels
            M_AXI_AWID    <= {ID_WIDTH{1'b0}};
            M_AXI_AWADDR  <= {ADDR_WIDTH{1'b0}};
            M_AXI_AWLEN   <= 8'd0;
            M_AXI_AWSIZE  <= 3'd0;
            M_AXI_AWBURST <= 2'd0;
            M_AXI_AWVALID <= 1'b0;
            M_AXI_WDATA   <= {LINE_WIDTH{1'b0}};
            M_AXI_WSTRB   <= {LINE_SIZE*4{1'b0}};
            M_AXI_WLAST   <= 1'b0;
            M_AXI_WVALID  <= 1'b0;
            M_AXI_BREADY  <= 1'b0;
            // AXI read channels
            M_AXI_ARID    <= {ID_WIDTH{1'b0}};
            M_AXI_ARADDR  <= {ADDR_WIDTH{1'b0}};
            M_AXI_ARLEN   <= 8'd0;
            M_AXI_ARSIZE  <= 3'd0;
            M_AXI_ARBURST <= 2'd0;
            M_AXI_ARVALID <= 1'b0;
            M_AXI_RREADY  <= 1'b0;
        end
        else begin
            case (state)

                // =============================================================
                // IDLE — accept a read or write request from the cache.
                // Writes are given priority (dirty write-back precedes alloc).
                // =============================================================
                S_IDLE: begin
                    if (mem_wr_en) begin
                        // Launch AXI write address phase
                        M_AXI_AWID    <= {ID_WIDTH{1'b0}};
                        M_AXI_AWADDR  <= mem_wr_addr;
                        M_AXI_AWLEN   <= BURST_LEN;
                        M_AXI_AWSIZE  <= BURST_SIZE;
                        M_AXI_AWBURST <= BURST_INCR;
                        M_AXI_AWVALID <= 1'b1;
                        // Pre-load write data beat
                        M_AXI_WDATA   <= mem_wr_data;
                        M_AXI_WSTRB   <= {(LINE_SIZE*4){1'b1}};
                        M_AXI_WLAST   <= 1'b1;   // single beat is always last
                        state         <= S_WR_ADDR;
                    end
                    else if (mem_rd_en) begin
                        // Launch AXI read address phase
                        M_AXI_ARID    <= {ID_WIDTH{1'b0}};
                        M_AXI_ARADDR  <= mem_rd_addr;
                        M_AXI_ARLEN   <= BURST_LEN;
                        M_AXI_ARSIZE  <= BURST_SIZE;
                        M_AXI_ARBURST <= BURST_INCR;
                        M_AXI_ARVALID <= 1'b1;
                        state         <= S_RD_ADDR;
                    end
                end

                // =============================================================
                // WRITE: AW handshake
                // =============================================================
                S_WR_ADDR: begin
                    if (M_AXI_AWREADY) begin
                        M_AXI_AWVALID <= 1'b0;
                        M_AXI_WVALID  <= 1'b1;   // present the (only) data beat
                        state         <= S_WR_DATA;
                    end
                end

                // =============================================================
                // WRITE: W handshake (single beat, WLAST=1)
                // =============================================================
                S_WR_DATA: begin
                    if (M_AXI_WREADY) begin
                        M_AXI_WVALID <= 1'b0;
                        M_AXI_WLAST  <= 1'b0;
                        M_AXI_BREADY <= 1'b1;
                        state        <= S_WR_RESP;
                    end
                end

                // =============================================================
                // WRITE: B handshake (response)
                // =============================================================
                S_WR_RESP: begin
                    if (M_AXI_BVALID) begin
                        M_AXI_BREADY <= 1'b0;
                        mem_wr_done  <= 1'b1;    // notify cache: write complete
                        state        <= S_WR_ACK;
                    end
                end

                // =============================================================
                // WRITE: hold done (level) until the cache drops its request,
                // preventing a spurious re-trigger of the same transaction.
                // =============================================================
                S_WR_ACK: begin
                    if (!mem_wr_en) begin
                        mem_wr_done <= 1'b0;
                        state       <= S_IDLE;
                    end
                end

                // =============================================================
                // READ: AR handshake
                // =============================================================
                S_RD_ADDR: begin
                    if (M_AXI_ARREADY) begin
                        M_AXI_ARVALID <= 1'b0;
                        M_AXI_RREADY  <= 1'b1;
                        state         <= S_RD_DATA;
                    end
                end

                // =============================================================
                // READ: R handshake (single beat, expect RLAST=1)
                // =============================================================
                S_RD_DATA: begin
                    if (M_AXI_RVALID) begin
                        mem_rd_data  <= M_AXI_RDATA;
                        mem_rd_valid <= 1'b1;    // notify cache: data ready
                        M_AXI_RREADY <= 1'b0;
                        state        <= S_RD_ACK;
                    end
                end

                // =============================================================
                // READ: hold valid (level) + data until the cache drops its
                // request, preventing a spurious re-trigger.
                // =============================================================
                S_RD_ACK: begin
                    if (!mem_rd_en) begin
                        mem_rd_valid <= 1'b0;
                        state        <= S_IDLE;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
`endif
