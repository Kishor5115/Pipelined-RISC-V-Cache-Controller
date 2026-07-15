`ifndef MEMORY_CYCLE_V
`define MEMORY_CYCLE_V
// =============================================================================
//? Memory_cycle.v — Memory Access Stage with Write Buffer
// =============================================================================
// - Integrates Write Buffer between pipeline and D-Cache
// - Store instructions push to Write Buffer (non-blocking if not full)
// - Load instructions check Write Buffer first (store-to-load forwarding)
// - Write Buffer drains to D-Cache in the background
// =============================================================================

module Memory_cycle(
    input wire clk,
    input wire rst,
    input wire RegwriteM,
    input wire [1:0] ResultSrcM,
    input wire MemwriteM,
    input wire [4:0] RdM,
    input wire [31:0] ALUResultM,
    input wire [31:0] WriteDataM,
    input wire [31:0] pc_plus4M,

    output wire DCacheStall,
    output wire RegwriteW,
    output wire [1:0] ResultSrcW,
    output wire [4:0] RdW,
    output wire [31:0] ALUResultW,
    output wire [31:0] ReadDataW,
    output wire [31:0] pc_plus4W,

    // ---- D-Cache ↔ L2 Interface (exposed to top level) ----
    output wire        dc_l2_req,
    output wire        dc_l2_we,
    output wire [31:0] dc_l2_addr,
    output wire [127:0] dc_l2_wdata,
    input  wire [127:0] dc_l2_rdata,
    input  wire        dc_l2_ready
);

    // Signals
    wire [31:0] ReadDataM_raw;
    wire mem_read = ResultSrcM[0];  // LW instruction
    wire dcache_stall;

    // =========================================================================
    //* Write Buffer internal signals
    // =========================================================================
    wire        wb_store_valid;
    wire        wb_load_hit;
    wire [31:0] wb_load_data;
    wire        wb_drain_valid;
    wire [31:0] wb_drain_addr;
    wire [31:0] wb_drain_data;
    wire        wb_drain_ack;
    wire        wb_full;
    wire        wb_empty;

    // Store pushes into write buffer (only on actual store instruction)
    assign wb_store_valid = MemwriteM && !wb_full;

    //=========================================================================
    //? Write Buffer Instance
    //=========================================================================
    // Write Buffer is used for:
    // 1. Buffering store instructions (non-blocking if not full)
    // 2. Forwarding data for load instructions that hit in the buffer
    // 3. Draining writes to D-Cache in the background
    // It exposes a simple interface:
    // - For stores: store_valid, store_addr, store_data
    // - For loads: load_valid, load_addr, load_hit, load_data
    // - For draining: drain_valid, drain_addr, drain_data, drain_ack
    // It also provides status signals: wb_full, wb_empty
    //=========================================================================
    Write_Buffer #(
        .ADDR_WIDTH(32),
        .DATA_WIDTH(32),
        .DEPTH(4)
    ) write_buf (
        .clk(clk),
        .rst_n(rst),
        .store_valid(wb_store_valid),
        .store_addr(ALUResultM),
        .store_data(WriteDataM),
        .load_valid(mem_read),
        .load_addr(ALUResultM),
        .load_hit(wb_load_hit),
        .load_data(wb_load_data),
        .drain_valid(wb_drain_valid),
        .drain_addr(wb_drain_addr),
        .drain_data(wb_drain_data),
        .drain_ack(wb_drain_ack),
        .wb_full(wb_full),
        .wb_empty(wb_empty)
    );

    // =========================================================================
    // TODO: D-Cache Instance
    // =========================================================================
    // D-Cache is used for:
    // 1. Load operations (when no WB hit)
    // 2. Drain writes from Write Buffer (background)
    
    // Drain logic: drain when cache is not busy with a load and WB has entries
    wire drain_active = wb_drain_valid && !mem_read && !dcache_stall;
    
    // Mux between load request and drain request
    wire        dcache_we   = drain_active ? 1'b1 : 1'b0;
    wire [31:0] dcache_addr = drain_active ? wb_drain_addr : ALUResultM;
    wire [31:0] dcache_wdata = drain_active ? wb_drain_data : 32'b0;
    wire        dcache_req  = (mem_read && !wb_load_hit) || drain_active;

    // Drain acknowledged when D-Cache accepts the write (hit in IDLE state)
    assign wb_drain_ack = drain_active && !dcache_stall;

    //=========================================================================
    //? D-Cache Instance (acting as Data Memory here)
    //=========================================================================
    L1_Cache #(
        .ADDR_WIDTH(32),
        .DATA_WIDTH(32),
        .LINE_SIZE(4),
`ifdef SYNTH_SMALL_CACHE
        .NUM_LINES(16),
`else
        .NUM_LINES(64),
`endif
        .READ_ONLY(0)
    ) d_cache (
        .clk(clk),
        .rst_n(rst),
        .cpu_addr(dcache_addr),
        .cpu_wdata(dcache_wdata),
        .cpu_we(dcache_we),
        .cpu_req(dcache_req),
        .cpu_rdata(ReadDataM_raw),
        .cpu_stall(dcache_stall),
        .l2_req(dc_l2_req),
        .l2_we(dc_l2_we),
        .l2_addr(dc_l2_addr),
        .l2_wdata(dc_l2_wdata),
        .l2_rdata(dc_l2_rdata),
        .l2_ready(dc_l2_ready)
    );

    // =========================================================================
    //* Read Data Mux (Write Buffer forwarding takes priority)
    // =========================================================================
    wire [31:0] ReadDataM = wb_load_hit ? wb_load_data : ReadDataM_raw;

    // =========================================================================
    // Stall Logic
    // =========================================================================
    // Stall on:
    // 1. Load miss in D-Cache (when no WB forwarding)
    // 2. Store when Write Buffer is full
    // 3. D-Cache busy with miss handling during a load
    wire load_stall  = mem_read && !wb_load_hit && dcache_stall;
    wire store_stall = MemwriteM && wb_full;
    assign DCacheStall = load_stall || store_stall;

    // MEM/WB Pipeline Register
    reg RegwriteM_W;
    reg [1:0] ResultSrcM_W;
    reg [4:0] RdM_W;
    reg [31:0] ALUResultM_W, ReadDataM_W, pc_plus4M_W;

    //=============================================================================
    //? Pipeline Register Logic for Memory to Writeback Stage
    //=============================================================================
    always @(posedge clk or negedge rst) 
    begin
        if (!rst) 
        begin
            RegwriteM_W <= 1'b0;
            ResultSrcM_W <= 2'b00;
            RdM_W <= 5'b00000;
            ALUResultM_W <= 32'h00000000;
            pc_plus4M_W <= 32'h00000000;
            ReadDataM_W <= 32'h00000000;
        end
        else if (!DCacheStall) 
        begin
            RegwriteM_W <= RegwriteM;
            ResultSrcM_W <= ResultSrcM;
            RdM_W <= RdM;
            ALUResultM_W <= ALUResultM;
            pc_plus4M_W <= pc_plus4M;
            ReadDataM_W <= ReadDataM;
        end
    end

    assign RegwriteW = (!rst) ? 1'b0 : RegwriteM_W;
    assign ResultSrcW = (!rst) ? 2'b00 : ResultSrcM_W;
    assign RdW = (!rst) ? 5'b00000 : RdM_W;
    assign ALUResultW = (!rst) ? 32'h00000000 : ALUResultM_W;
    assign pc_plus4W = (!rst) ? 32'h00000000 : pc_plus4M_W;
    assign ReadDataW = (!rst) ? 32'h00000000 : ReadDataM_W;

endmodule
`endif
