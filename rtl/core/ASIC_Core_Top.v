`ifndef ASIC_CORE_TOP_V
`define ASIC_CORE_TOP_V
// =============================================================================
// ASIC_Core_Top.v — RISC-V Core + Cache Hierarchy ASIC Hard Block
// =============================================================================
// Standalone, synthesizable macro for hardening: contains the full 5-stage
// pipeline, branch predictor, L1 I/D caches, write buffer, unified L2 cache,
// and the AXI4-Full master adapter — but NOT Main_Memory.
//
// The AXI4-Full master interface is exposed as top-level I/O so the block can
// be integrated against any external AXI4-Full memory/interconnect.
//
//   I-Cache → L2 ─┐
//                 ├─ AXI4_Adapter ── AXI4-Full Master (top-level ports)
//   D-Cache → L2 ─┘
//
// Differs from Pipeline_Top: USE_CACHE is hardwired (no parameter / generate),
// and no internal memory is instantiated.
// =============================================================================

module ASIC_Core_Top #(
    // Cache geometry (overridable via SYNTH_PARAMETERS for synthesis)
    parameter L2_NUM_SETS   = 128,  // L2 sets  (default 128)
    parameter L2_NUM_WAYS   = 4     // L2 ways  (default 4)
)(
    input  wire        clk,
    input  wire        rst,

    // ---- AXI4-Full Master Interface (to external memory/interconnect) ----
    // Write Address Channel
    output wire [3:0]   M_AXI_AWID,
    output wire [31:0]  M_AXI_AWADDR,
    output wire [7:0]   M_AXI_AWLEN,
    output wire [2:0]   M_AXI_AWSIZE,
    output wire [1:0]   M_AXI_AWBURST,
    output wire         M_AXI_AWVALID,
    input  wire         M_AXI_AWREADY,
    // Write Data Channel
    output wire [127:0] M_AXI_WDATA,
    output wire [15:0]  M_AXI_WSTRB,
    output wire         M_AXI_WLAST,
    output wire         M_AXI_WVALID,
    input  wire         M_AXI_WREADY,
    // Write Response Channel
    input  wire [3:0]   M_AXI_BID,
    input  wire [1:0]   M_AXI_BRESP,
    input  wire         M_AXI_BVALID,
    output wire         M_AXI_BREADY,
    // Read Address Channel
    output wire [3:0]   M_AXI_ARID,
    output wire [31:0]  M_AXI_ARADDR,
    output wire [7:0]   M_AXI_ARLEN,
    output wire [2:0]   M_AXI_ARSIZE,
    output wire [1:0]   M_AXI_ARBURST,
    output wire         M_AXI_ARVALID,
    input  wire         M_AXI_ARREADY,
    // Read Data Channel
    input  wire [3:0]   M_AXI_RID,
    input  wire [127:0] M_AXI_RDATA,
    input  wire [1:0]   M_AXI_RRESP,
    input  wire         M_AXI_RLAST,
    input  wire         M_AXI_RVALID,
    output wire         M_AXI_RREADY
);

    // =========================================================================
    // Pipeline Stage Signals
    // =========================================================================
    wire [31:0] PCD, InstrD, pc_plus4D;
    wire RegwriteE, MemwriteE, JumpE, branchE, ALUSrcE;
    wire [1:0] ResultSrcE;
    wire [3:0] ALUControlE;
    wire [4:0] RdE, Rs1E, Rs2E;
    wire [2:0] funct3E;
    wire [31:0] RD1E, RD2E, immExtE, PCE, pc_plus4E;
    wire PCSrcE;
    wire RegwriteM, MemwriteM;
    wire [1:0] ResultSrcM;
    wire [4:0] RdM;
    wire [31:0] PC_TargetE, ALUResultM, WriteDataM, pc_plus4M;
    wire RegwriteW;
    wire [1:0] ResultSrcW;
    wire [4:0] RdW;
    wire [31:0] ALUResultW, ReadDataW, pc_plus4W, ResultW;

    // =========================================================================
    // Hazard and Branch Prediction Signals
    // =========================================================================
    wire [1:0] ForwardAE, ForwardBE;
    wire StallF, StallD, StallE;
    wire FlushD, FlushE;
    wire icache_stall;
    wire dcache_stall;
    wire predict_taken_F, btb_hit;
    wire [31:0] predict_target_F;
    wire branch_taken_E;
    wire ZeroE;

    reg predict_taken_D, predict_taken_E_reg;
    assign branch_taken_E = PCSrcE;

    // =========================================================================
    // Branch Predictor
    // =========================================================================
    Branch_Predictor #(
        .BTB_SIZE(64),
        .BHT_SIZE(256)
    ) branch_pred (
        .clk(clk),
        .rst(rst),
        .pc_F(PCD),
        .predict_taken(predict_taken_F),
        .predict_target(predict_target_F),
        .btb_hit(btb_hit),
        .branch_E(branchE),
        .jump_E(JumpE),
        .branch_taken_E(branch_taken_E),
        .pc_E(PCE),
        .target_E(PC_TargetE)
    );

    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            predict_taken_D <= 1'b0;
            predict_taken_E_reg <= 1'b0;
        end
        else if (!StallD) begin
            predict_taken_D <= predict_taken_F & btb_hit;
            predict_taken_E_reg <= predict_taken_D;
        end
    end

    // =========================================================================
    // Decode Stage
    // =========================================================================
    Decode_cycle Decode_cycle (
        .clk(clk), .rst(rst),
        .PCD(PCD), .pc_plus4D(pc_plus4D), .InstrD(InstrD),
        .RegwriteW(RegwriteW), .RdW(RdW), .ResultW(ResultW),
        .RegwriteE(RegwriteE), .MemwriteE(MemwriteE),
        .ResultSrcE(ResultSrcE), .JumpE(JumpE), .branchE(branchE),
        .ALUControlE(ALUControlE), .ALUSrcE(ALUSrcE),
        .RD1E(RD1E), .RD2E(RD2E), .immExtE(immExtE),
        .PCE(PCE), .RdE(RdE), .pc_plus4E(pc_plus4E),
        .Rs1E(Rs1E), .Rs2E(Rs2E), .funct3E(funct3E),
        .StallD(StallD), .FlushE(FlushE)
    );

    // =========================================================================
    // Execute Stage
    // =========================================================================
    Execute_cycle Execute_cycle (
        .clk(clk), .rst(rst),
        .RegwriteE(RegwriteE), .ResultSrcE(ResultSrcE),
        .ALUSrcE(ALUSrcE), .MemwriteE(MemwriteE),
        .JumpE(JumpE), .branchE(branchE),
        .ALUControlE(ALUControlE), .funct3E(funct3E),
        .ALUResultW(ALUResultM), .RdE(RdE),
        .RD1E(RD1E), .RD2E(RD2E), .PCE(PCE),
        .immExtE(immExtE), .pc_plus4E(pc_plus4E),
        .PCSrcE(PCSrcE), .RegwriteM(RegwriteM),
        .ResultSrcM(ResultSrcM), .MemwriteM(MemwriteM),
        .ALUResultM(ALUResultM), .WriteDataM(WriteDataM),
        .RdM(RdM), .pc_plus4M(pc_plus4M),
        .PC_TargetE(PC_TargetE),
        .ForwardAE(ForwardAE), .ForwardBE(ForwardBE),
        .ResultW(ResultW), .StallE(StallE), .ZeroE(ZeroE)
    );

    // =========================================================================
    // WriteBack Stage
    // =========================================================================
    WriteBack_cycle WriteBack_cycle (
        .clk(clk), .rst(rst),
        .RegwriteW(RegwriteW), .ResultSrcW(ResultSrcW),
        .ALUResultW(ALUResultW), .ReadDataW(ReadDataW),
        .RdW(RdW), .pc_plus4W(pc_plus4W), .ResultW(ResultW)
    );

    // =========================================================================
    // Hazard Unit
    // =========================================================================
    Hazard_unit Hazard (
        .rst(rst),
        .RegwriteM(RegwriteM), .RegwriteW(RegwriteW),
        .RdM(RdM), .RdW(RdW),
        .Rs1E(Rs1E), .Rs2E(Rs2E),
        .ICacheStall(icache_stall), .DCacheStall(dcache_stall),
        .branch_E(branchE), .jump_E(JumpE),
        .predict_taken_E(predict_taken_E_reg),
        .branch_taken_E(branch_taken_E),
        .ResultSrcE_0(ResultSrcE[0]), .RdE(RdE),
        .Rs1D(InstrD[19:15]), .Rs2D(InstrD[24:20]),
        .ForwardAE(ForwardAE), .ForwardBE(ForwardBE),
        .StallF(StallF), .StallD(StallD), .StallE(StallE),
        .FlushD(FlushD), .FlushE(FlushE)
    );

    // =========================================================================
    // Cache Hierarchy (USE_CACHE hardwired = 1)
    // I-Cache → L2 → AXI4_Adapter → AXI4-Full Master (top-level)
    // D-Cache (+ Write Buffer) → L2 → AXI4_Adapter → AXI4-Full Master
    // =========================================================================

    // I-Cache ↔ L2 Interconnect
    wire        ic_l2_req, ic_l2_we;
    wire [31:0] ic_l2_addr;
    wire [127:0] ic_l2_wdata, ic_l2_rdata;
    wire        ic_l2_ready;

    // D-Cache ↔ L2 Interconnect
    wire        dc_l2_req, dc_l2_we;
    wire [31:0] dc_l2_addr;
    wire [127:0] dc_l2_wdata, dc_l2_rdata;
    wire        dc_l2_ready;

    // L2 ↔ AXI4_Adapter generic line-memory port
    wire [31:0]  l2_mem_rd_addr, l2_mem_wr_addr;
    wire [127:0] l2_mem_wr_data, l2_mem_rd_data;
    wire         l2_mem_rd_en, l2_mem_rd_valid;
    wire         l2_mem_wr_en, l2_mem_wr_done;

    // Fetch Stage (with I-Cache)
    Fetch_cycle Fetch_cycle (
        .clk(clk),
        .rst(rst),
        .PCSrcE(PCSrcE),
        .PC_TargetE(PC_TargetE),
        .PCD(PCD),
        .InstrD(InstrD),
        .pc_plus4D(pc_plus4D),
        .StallF(StallF),
        .FlushD(FlushD),
        .predict_taken(1'b0),
        .predict_target(32'd0),
        .ICacheStall(icache_stall),
        .ic_l2_req(ic_l2_req),
        .ic_l2_we(ic_l2_we),
        .ic_l2_addr(ic_l2_addr),
        .ic_l2_wdata(ic_l2_wdata),
        .ic_l2_rdata(ic_l2_rdata),
        .ic_l2_ready(ic_l2_ready)
    );

    // Memory Stage (with D-Cache + Write Buffer)
    Memory_cycle Memory_cycle (
        .clk(clk),
        .rst(rst),
        .RegwriteM(RegwriteM),
        .ResultSrcM(ResultSrcM),
        .MemwriteM(MemwriteM),
        .RdM(RdM),
        .ALUResultM(ALUResultM),
        .WriteDataM(WriteDataM),
        .pc_plus4M(pc_plus4M),
        .RegwriteW(RegwriteW),
        .ResultSrcW(ResultSrcW),
        .ALUResultW(ALUResultW),
        .RdW(RdW),
        .ReadDataW(ReadDataW),
        .pc_plus4W(pc_plus4W),
        .DCacheStall(dcache_stall),
        .dc_l2_req(dc_l2_req),
        .dc_l2_we(dc_l2_we),
        .dc_l2_addr(dc_l2_addr),
        .dc_l2_wdata(dc_l2_wdata),
        .dc_l2_rdata(dc_l2_rdata),
        .dc_l2_ready(dc_l2_ready)
    );

    // Unified L2 Cache (generic line-memory master port)
    L2_Cache #(
        .ADDR_WIDTH(32),
        .DATA_WIDTH(32),
        .LINE_SIZE(4),
        .NUM_SETS(L2_NUM_SETS),
        .NUM_WAYS(L2_NUM_WAYS),
        .L2_LATENCY(3)
    ) l2_cache (
        .clk(clk),
        .rst_n(rst),
        .ic_req(ic_l2_req),
        .ic_we(ic_l2_we),
        .ic_addr(ic_l2_addr),
        .ic_wdata(ic_l2_wdata),
        .ic_rdata(ic_l2_rdata),
        .ic_ready(ic_l2_ready),
        .dc_req(dc_l2_req),
        .dc_we(dc_l2_we),
        .dc_addr(dc_l2_addr),
        .dc_wdata(dc_l2_wdata),
        .dc_rdata(dc_l2_rdata),
        .dc_ready(dc_l2_ready),
        // Generic line-memory master port
        .mem_rd_addr(l2_mem_rd_addr),
        .mem_rd_en(l2_mem_rd_en),
        .mem_rd_data(l2_mem_rd_data),
        .mem_rd_valid(l2_mem_rd_valid),
        .mem_wr_addr(l2_mem_wr_addr),
        .mem_wr_data(l2_mem_wr_data),
        .mem_wr_en(l2_mem_wr_en),
        .mem_wr_done(l2_mem_wr_done)
    );

    // AXI4-Full Master Adapter — drives the top-level AXI ports
    AXI4_Adapter #(
        .ADDR_WIDTH(32), .DATA_WIDTH(32),
        .LINE_SIZE(4), .ID_WIDTH(4)
    ) axi_adapter (
        .clk(clk), .rst_n(rst),
        // Upstream generic line-memory port
        .mem_rd_en(l2_mem_rd_en),
        .mem_rd_addr(l2_mem_rd_addr),
        .mem_rd_data(l2_mem_rd_data),
        .mem_rd_valid(l2_mem_rd_valid),
        .mem_wr_en(l2_mem_wr_en),
        .mem_wr_addr(l2_mem_wr_addr),
        .mem_wr_data(l2_mem_wr_data),
        .mem_wr_done(l2_mem_wr_done),
        // Downstream AXI4-Full master → top-level ports
        .M_AXI_AWID(M_AXI_AWID), .M_AXI_AWADDR(M_AXI_AWADDR),
        .M_AXI_AWLEN(M_AXI_AWLEN), .M_AXI_AWSIZE(M_AXI_AWSIZE),
        .M_AXI_AWBURST(M_AXI_AWBURST), .M_AXI_AWVALID(M_AXI_AWVALID),
        .M_AXI_AWREADY(M_AXI_AWREADY),
        .M_AXI_WDATA(M_AXI_WDATA), .M_AXI_WSTRB(M_AXI_WSTRB),
        .M_AXI_WLAST(M_AXI_WLAST), .M_AXI_WVALID(M_AXI_WVALID),
        .M_AXI_WREADY(M_AXI_WREADY),
        .M_AXI_BID(M_AXI_BID), .M_AXI_BRESP(M_AXI_BRESP),
        .M_AXI_BVALID(M_AXI_BVALID), .M_AXI_BREADY(M_AXI_BREADY),
        .M_AXI_ARID(M_AXI_ARID), .M_AXI_ARADDR(M_AXI_ARADDR),
        .M_AXI_ARLEN(M_AXI_ARLEN), .M_AXI_ARSIZE(M_AXI_ARSIZE),
        .M_AXI_ARBURST(M_AXI_ARBURST), .M_AXI_ARVALID(M_AXI_ARVALID),
        .M_AXI_ARREADY(M_AXI_ARREADY),
        .M_AXI_RID(M_AXI_RID), .M_AXI_RDATA(M_AXI_RDATA),
        .M_AXI_RRESP(M_AXI_RRESP), .M_AXI_RLAST(M_AXI_RLAST),
        .M_AXI_RVALID(M_AXI_RVALID), .M_AXI_RREADY(M_AXI_RREADY)
    );

endmodule
`endif
