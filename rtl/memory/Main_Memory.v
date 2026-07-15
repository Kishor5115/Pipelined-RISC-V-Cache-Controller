`ifndef MAIN_MEMORY_V
`define MAIN_MEMORY_V
// =============================================================================
//? Main_Memory.v — External Main Memory with AXI4-Full Slave Interface
// =============================================================================
// - Word-addressable internal storage, line-width external interface
// - Full AXI4-Full slave: AW/W/B/AR/R channels with ID, LEN, SIZE, BURST,
//   WLAST/RLAST sideband (single-beat INCR bursts: AWLEN/ARLEN = 0)
// - Configurable latency (default 10 cycles)
// - FSM: IDLE → RD_ACCESS/WR_ACCESS → RD_RESP/WR_RESP
// =============================================================================

module Main_Memory #(
    parameter ADDR_WIDTH  = 32,
    parameter DATA_WIDTH  = 32,
    parameter LINE_SIZE   = 4,       // Words per cache line
    parameter MEM_DEPTH   = 4096,    // Number of addressable words (16 KB)
    parameter LATENCY     = 10,      // Access latency in clock cycles
    parameter ID_WIDTH    = 4
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // ---- AXI4-Full Slave Interface ----
    // Write Address Channel
    input  wire [ID_WIDTH-1:0]     S_AXI_AWID,
    input  wire [ADDR_WIDTH-1:0]   S_AXI_AWADDR,
    input  wire [7:0]              S_AXI_AWLEN,
    input  wire [2:0]              S_AXI_AWSIZE,
    input  wire [1:0]              S_AXI_AWBURST,
    input  wire                    S_AXI_AWVALID,
    output reg                     S_AXI_AWREADY,
    // Write Data Channel
    input  wire [LINE_SIZE*DATA_WIDTH-1:0] S_AXI_WDATA,
    input  wire [LINE_SIZE*4-1:0]  S_AXI_WSTRB,
    input  wire                    S_AXI_WLAST,
    input  wire                    S_AXI_WVALID,
    output reg                     S_AXI_WREADY,
    // Write Response Channel
    output reg  [ID_WIDTH-1:0]     S_AXI_BID,
    output reg  [1:0]              S_AXI_BRESP,
    output reg                     S_AXI_BVALID,
    input  wire                    S_AXI_BREADY,
    // Read Address Channel
    input  wire [ID_WIDTH-1:0]     S_AXI_ARID,
    input  wire [ADDR_WIDTH-1:0]   S_AXI_ARADDR,
    input  wire [7:0]              S_AXI_ARLEN,
    input  wire [2:0]              S_AXI_ARSIZE,
    input  wire [1:0]              S_AXI_ARBURST,
    input  wire                    S_AXI_ARVALID,
    output reg                     S_AXI_ARREADY,
    // Read Data Channel
    output reg  [ID_WIDTH-1:0]     S_AXI_RID,
    output reg  [LINE_SIZE*DATA_WIDTH-1:0] S_AXI_RDATA,
    output reg  [1:0]              S_AXI_RRESP,
    output reg                     S_AXI_RLAST,
    output reg                     S_AXI_RVALID,
    input  wire                    S_AXI_RREADY
);

    // =========================================================================
    //* Local Parameters
    // =========================================================================
    localparam LINE_WIDTH  = LINE_SIZE * DATA_WIDTH;   // 128 bits
    localparam OFFSET_BITS = 2;                        // Byte offset
    localparam WORD_BITS   = $clog2(LINE_SIZE);        // 2

    // =========================================================================
    //* Memory Array / Macro Interfaces
    // =========================================================================
    localparam NUM_LINES = MEM_DEPTH / LINE_SIZE;
`ifndef USE_OPENRAM
    reg [LINE_WIDTH-1:0] mem [0:NUM_LINES-1];
`endif

    // =========================================================================
    // Reset/initialization
    // =========================================================================
    // Memory contents are left uninitialized for synthesis; testbench writes
    // required program/data values explicitly.

    // =========================================================================
    // Memory Read/Write Data Path
    // =========================================================================
    wire ram_we = (state == S_WR_ACC && counter >= LATENCY - 1);
    // Line index for the memory array
    wire [$clog2(NUM_LINES)-1:0] line_idx =
        latched_addr[OFFSET_BITS + WORD_BITS +: $clog2(NUM_LINES)];

    wire [LINE_WIDTH-1:0] ram_rdata;

`ifndef USE_OPENRAM
    reg [LINE_WIDTH-1:0] ram_rdata_reg;
    assign ram_rdata = ram_rdata_reg;

    always @(posedge clk) begin
        if (ram_we)
            mem[line_idx] <= latched_wdata;
        ram_rdata_reg <= mem[line_idx];
    end
`else
    // Map 128-bit line to 4x 32-bit OpenRAM macros (1024 lines total).
    // Each macro holds one word lane across all lines.
    wire sram_csb0 = (state == S_RD_ACC || state == S_WR_ACC) ? 1'b0 : 1'b1;
    wire sram_web0 = (state == S_WR_ACC) ? 1'b0 : 1'b1;
    wire [3:0] sram_wmask0 = 4'b1111;
    wire sram_spare_wen0 = 1'b0;

    wire [32:0] sram_dout0;
    wire [32:0] sram_dout1;
    wire [32:0] sram_dout2;
    wire [32:0] sram_dout3;

    wire [32:0] sram_din0 = {1'b0, latched_wdata[31:0]};
    wire [32:0] sram_din1 = {1'b0, latched_wdata[63:32]};
    wire [32:0] sram_din2 = {1'b0, latched_wdata[95:64]};
    wire [32:0] sram_din3 = {1'b0, latched_wdata[127:96]};

    wire [10:0] sram_addr = {1'b0, line_idx};

    sky130_sram_4kbyte_1rw_32x1024_8 sram_word0 (
        .clk0(clk),
        .csb0(sram_csb0),
        .web0(sram_web0),
        .wmask0(sram_wmask0),
        .spare_wen0(sram_spare_wen0),
        .addr0(sram_addr),
        .din0(sram_din0),
        .dout0(sram_dout0)
    );

    sky130_sram_4kbyte_1rw_32x1024_8 sram_word1 (
        .clk0(clk),
        .csb0(sram_csb0),
        .web0(sram_web0),
        .wmask0(sram_wmask0),
        .spare_wen0(sram_spare_wen0),
        .addr0(sram_addr),
        .din0(sram_din1),
        .dout0(sram_dout1)
    );

    sky130_sram_4kbyte_1rw_32x1024_8 sram_word2 (
        .clk0(clk),
        .csb0(sram_csb0),
        .web0(sram_web0),
        .wmask0(sram_wmask0),
        .spare_wen0(sram_spare_wen0),
        .addr0(sram_addr),
        .din0(sram_din2),
        .dout0(sram_dout2)
    );

    sky130_sram_4kbyte_1rw_32x1024_8 sram_word3 (
        .clk0(clk),
        .csb0(sram_csb0),
        .web0(sram_web0),
        .wmask0(sram_wmask0),
        .spare_wen0(sram_spare_wen0),
        .addr0(sram_addr),
        .din0(sram_din3),
        .dout0(sram_dout3)
    );

    assign ram_rdata = {sram_dout3[31:0], sram_dout2[31:0],
                        sram_dout1[31:0], sram_dout0[31:0]};
`endif

    // =========================================================================
    // FSM
    // =========================================================================
    localparam [2:0] S_IDLE     = 3'b000;
    localparam [2:0] S_RD_ACC   = 3'b001;  // Read access with latency
    localparam [2:0] S_RD_RESP  = 3'b010;  // Read response phase
    localparam [2:0] S_WR_ACC   = 3'b011;  // Write access with latency
    localparam [2:0] S_WR_RESP  = 3'b100;  // Write response phase

    reg [2:0]  state;
    reg [$clog2(LATENCY):0] counter;

    // Latched request
    reg [ADDR_WIDTH-1:0]   latched_addr;
    reg [LINE_WIDTH-1:0]   latched_wdata;
    reg [ID_WIDTH-1:0]     latched_id;

    // =========================================================================
    // FSM Logic — AXI4-Lite Slave
    // =========================================================================
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= S_IDLE;
            counter       <= 0;
            latched_addr  <= 0;
            latched_wdata <= 0;
            S_AXI_AWREADY <= 1'b0;
            S_AXI_WREADY  <= 1'b0;
            S_AXI_BVALID  <= 1'b0;
            S_AXI_ARREADY <= 1'b0;
            S_AXI_RVALID  <= 1'b0;
            S_AXI_RDATA   <= 0;
            S_AXI_BRESP   <= 0;
            S_AXI_RRESP   <= 0;
            S_AXI_BID     <= 0;
            S_AXI_RID     <= 0;
            S_AXI_RLAST   <= 1'b0;
            latched_id    <= 0;
        end
        else begin
            case (state)

                // =============================================================
                // IDLE — Accept read or write address
                // =============================================================
                S_IDLE: begin
                    S_AXI_AWREADY <= 1'b0;
                    S_AXI_WREADY  <= 1'b0;
                    S_AXI_ARREADY <= 1'b0;
                    S_AXI_BVALID  <= 1'b0;
                    S_AXI_RVALID  <= 1'b0;

                    if (S_AXI_ARVALID) begin
                        S_AXI_ARREADY <= 1'b1;
                        latched_addr  <= S_AXI_ARADDR;
                        latched_id    <= S_AXI_ARID;
                        counter       <= 0;
                        state         <= S_RD_ACC;
                    end
                    else if (S_AXI_AWVALID) begin
                        S_AXI_AWREADY <= 1'b1;
                        latched_addr  <= S_AXI_AWADDR;
                        latched_id    <= S_AXI_AWID;
                        counter       <= 0;
                        state         <= S_WR_ACC;
                    end
                end

                // =============================================================
                // RD_ACC — Simulate read latency
                // =============================================================
                S_RD_ACC: begin
                    S_AXI_ARREADY <= 1'b0;
                    if (counter >= LATENCY - 1) begin
                        S_AXI_RDATA  <= ram_rdata;
                        S_AXI_RRESP  <= 2'b00;
                        S_AXI_RID    <= latched_id;
                        S_AXI_RLAST  <= 1'b1;   // single-beat burst
                        S_AXI_RVALID <= 1'b1;
                        state        <= S_RD_RESP;
                    end
                    else begin
                        counter <= counter + 1;
                    end
                end

                // =============================================================
                // RD_RESP — Hold read data until master accepts
                // =============================================================
                S_RD_RESP: begin
                    if (S_AXI_RREADY) begin
                        S_AXI_RVALID <= 1'b0;
                        S_AXI_RLAST  <= 1'b0;
                        state        <= S_IDLE;
                    end
                end

                // =============================================================
                // WR_ACC — Wait for write data, then simulate write latency
                // =============================================================
                S_WR_ACC: begin
                    S_AXI_AWREADY <= 1'b0;
                    if (S_AXI_WVALID && !S_AXI_WREADY) begin
                        S_AXI_WREADY  <= 1'b1;
                        latched_wdata <= S_AXI_WDATA;
                    end
                    else begin
                        S_AXI_WREADY <= 1'b0;
                    end

                    if (counter >= LATENCY - 1) begin
                        S_AXI_BRESP  <= 2'b00;
                        S_AXI_BID    <= latched_id;
                        S_AXI_BVALID <= 1'b1;
                        state        <= S_WR_RESP;
                    end
                    else begin
                        counter <= counter + 1;
                    end
                end

                // =============================================================
                // WR_RESP — Hold write response until master accepts
                // =============================================================
                S_WR_RESP: begin
                    S_AXI_WREADY <= 1'b0;
                    if (S_AXI_BREADY) begin
                        S_AXI_BVALID <= 1'b0;
                        state        <= S_IDLE;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
`endif
