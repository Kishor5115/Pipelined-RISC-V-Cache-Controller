`ifndef PIPELINE_TOP_V
`define PIPELINE_TOP_V
// =============================================================================
// Pipeline_Top.v — RISC-V 5-Stage Pipelined Processor Top Module
// =============================================================================
// Harvard Architecture with parameterized cache hierarchy:
//   USE_CACHE=1: I-Cache → L2 Cache → AXI4-Lite → Main Memory
//                D-Cache (with Write Buffer) → L2 Cache → AXI4-Lite → Main Memory
//   USE_CACHE=0: Direct Mem_ReadOnly → AXI4-Lite → Main Memory (separate I/D)
// Branch Prediction, Hazard Detection, Data Forwarding
// =============================================================================

module Pipeline_Top #(
    parameter USE_CACHE = 1    // 1 = full cache hierarchy, 0 = direct memory
)(
    input clk, rst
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
    // Decode Stage (common to both modes)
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
    // Execute Stage (common to both modes)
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
    // WriteBack Stage (common to both modes)
    // =========================================================================
    WriteBack_cycle WriteBack_cycle (
        .clk(clk), .rst(rst),
        .RegwriteW(RegwriteW), .ResultSrcW(ResultSrcW),
        .ALUResultW(ALUResultW), .ReadDataW(ReadDataW),
        .RdW(RdW), .pc_plus4W(pc_plus4W), .ResultW(ResultW)
    );

    // =========================================================================
    // Hazard Unit (common to both modes)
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
    // TODO : GENERATE: Cache vs No-Cache Memory Subsystem
    // =========================================================================
    generate
    if (USE_CACHE == 1) begin : gen_cache
        // =====================================================================
        // MODE: Full Cache Hierarchy
        // I-Cache → L2 → AXI4-Lite → Main Memory
        // D-Cache (+ Write Buffer) → L2 → AXI4-Lite → Main Memory
        // =====================================================================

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

        // AXI4-Full interconnect (Adapter Master ↔ Main Memory Slave)
        wire [3:0]   axi_awid;
        wire [31:0]  axi_awaddr;
        wire [7:0]   axi_awlen;
        wire [2:0]   axi_awsize;
        wire [1:0]   axi_awburst;
        wire         axi_awvalid, axi_awready;
        wire [127:0] axi_wdata;
        wire [15:0]  axi_wstrb;
        wire         axi_wlast;
        wire         axi_wvalid, axi_wready;
        wire [3:0]   axi_bid;
        wire [1:0]   axi_bresp;
        wire         axi_bvalid, axi_bready;
        wire [3:0]   axi_arid;
        wire [31:0]  axi_araddr;
        wire [7:0]   axi_arlen;
        wire [2:0]   axi_arsize;
        wire [1:0]   axi_arburst;
        wire         axi_arvalid, axi_arready;
        wire [3:0]   axi_rid;
        wire [127:0] axi_rdata;
        wire [1:0]   axi_rresp;
        wire         axi_rlast;
        wire         axi_rvalid, axi_rready;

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
            .NUM_SETS(128),
            .NUM_WAYS(4), 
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

        // AXI4-Full Master Adapter (line-mem port → AXI4-Full bursts)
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
            // Downstream AXI4-Full master
            .M_AXI_AWID(axi_awid), .M_AXI_AWADDR(axi_awaddr),
            .M_AXI_AWLEN(axi_awlen), .M_AXI_AWSIZE(axi_awsize),
            .M_AXI_AWBURST(axi_awburst), .M_AXI_AWVALID(axi_awvalid),
            .M_AXI_AWREADY(axi_awready),
            .M_AXI_WDATA(axi_wdata), .M_AXI_WSTRB(axi_wstrb),
            .M_AXI_WLAST(axi_wlast), .M_AXI_WVALID(axi_wvalid),
            .M_AXI_WREADY(axi_wready),
            .M_AXI_BID(axi_bid), .M_AXI_BRESP(axi_bresp),
            .M_AXI_BVALID(axi_bvalid), .M_AXI_BREADY(axi_bready),
            .M_AXI_ARID(axi_arid), .M_AXI_ARADDR(axi_araddr),
            .M_AXI_ARLEN(axi_arlen), .M_AXI_ARSIZE(axi_arsize),
            .M_AXI_ARBURST(axi_arburst), .M_AXI_ARVALID(axi_arvalid),
            .M_AXI_ARREADY(axi_arready),
            .M_AXI_RID(axi_rid), .M_AXI_RDATA(axi_rdata),
            .M_AXI_RRESP(axi_rresp), .M_AXI_RLAST(axi_rlast),
            .M_AXI_RVALID(axi_rvalid), .M_AXI_RREADY(axi_rready)
        );

        // Main Memory (AXI4-Full Slave)
        Main_Memory #(
            .ADDR_WIDTH(32), .LINE_SIZE(4),
            .MEM_DEPTH(4096), .LATENCY(10)
        ) main_mem (
            .clk(clk), .rst_n(rst),
            .S_AXI_AWID(axi_awid), .S_AXI_AWADDR(axi_awaddr),
            .S_AXI_AWLEN(axi_awlen), .S_AXI_AWSIZE(axi_awsize),
            .S_AXI_AWBURST(axi_awburst), .S_AXI_AWVALID(axi_awvalid),
            .S_AXI_AWREADY(axi_awready),
            .S_AXI_WDATA(axi_wdata), .S_AXI_WSTRB(axi_wstrb),
            .S_AXI_WLAST(axi_wlast), .S_AXI_WVALID(axi_wvalid),
            .S_AXI_WREADY(axi_wready),
            .S_AXI_BID(axi_bid), .S_AXI_BRESP(axi_bresp),
            .S_AXI_BVALID(axi_bvalid), .S_AXI_BREADY(axi_bready),
            .S_AXI_ARID(axi_arid), .S_AXI_ARADDR(axi_araddr),
            .S_AXI_ARLEN(axi_arlen), .S_AXI_ARSIZE(axi_arsize),
            .S_AXI_ARBURST(axi_arburst), .S_AXI_ARVALID(axi_arvalid),
            .S_AXI_ARREADY(axi_arready),
            .S_AXI_RID(axi_rid), .S_AXI_RDATA(axi_rdata),
            .S_AXI_RRESP(axi_rresp), .S_AXI_RLAST(axi_rlast),
            .S_AXI_RVALID(axi_rvalid), .S_AXI_RREADY(axi_rready)
        );

    end else begin : gen_nocache
        // =====================================================================
        // MODE: Direct Memory Access (No Cache)
        // Mem_ReadOnly → AXI4-Lite → Main Memory (separate I/D memories)
        // =====================================================================

        // I-Mem AXI interconnect
        wire [3:0]   imem_arid;
        wire [31:0]  imem_araddr;
        wire [7:0]   imem_arlen;
        wire [2:0]   imem_arsize;
        wire [1:0]   imem_arburst;
        wire         imem_arvalid, imem_arready;
        wire [3:0]   imem_rid;
        wire [127:0] imem_rdata;
        wire [1:0]   imem_rresp;
        wire         imem_rlast;
        wire         imem_rvalid, imem_rready;

        // D-Mem AXI interconnect
        wire [3:0]   dmem_arid;
        wire [31:0]  dmem_araddr;
        wire [7:0]   dmem_arlen;
        wire [2:0]   dmem_arsize;
        wire [1:0]   dmem_arburst;
        wire         dmem_arvalid, dmem_arready;
        wire [3:0]   dmem_rid;
        wire [127:0] dmem_rdata;
        wire [1:0]   dmem_rresp;
        wire         dmem_rlast;
        wire         dmem_rvalid, dmem_rready;

        // ---- Fetch with Mem_ReadOnly ----
        wire [31:0] PC_F_nc, PCF_nc, pc_plus4F_nc, InstrF_nc;
        wire [31:0] PC_next_predicted_nc;
        wire imem_stall;
        reg [31:0] InstrF_D_nc, PCF_D_nc, pc_plus4F_D_nc;

        PC_Adder pc_adderF_nc (
            .a(PCF_nc), .b(32'h00000004), .c(pc_plus4F_nc)
        );

        assign PC_next_predicted_nc = pc_plus4F_nc;

        mux PC_Mux_nc (
            .a(PC_next_predicted_nc), .b(PC_TargetE),
            .c(PC_F_nc), .sel(PCSrcE)
        );

        P_C program_counter_nc (
            .clk(clk), .rst(rst), .PC(PCF_nc),
            .PCNext(PC_F_nc), .en(~StallF)
        );

        Mem_ReadOnly #(
            .ADDR_WIDTH(32), .DATA_WIDTH(32), .LINE_SIZE(4)
        ) imem_if (
            .clk(clk), .rst_n(rst),
            .cpu_req(rst), .cpu_addr(PCF_nc),
            .cpu_rdata(InstrF_nc), .cpu_stall(imem_stall),
            .M_AXI_ARID(imem_arid), .M_AXI_ARADDR(imem_araddr),
            .M_AXI_ARLEN(imem_arlen), .M_AXI_ARSIZE(imem_arsize),
            .M_AXI_ARBURST(imem_arburst), .M_AXI_ARVALID(imem_arvalid),
            .M_AXI_ARREADY(imem_arready),
            .M_AXI_RID(imem_rid), .M_AXI_RDATA(imem_rdata),
            .M_AXI_RRESP(imem_rresp), .M_AXI_RLAST(imem_rlast),
            .M_AXI_RVALID(imem_rvalid), .M_AXI_RREADY(imem_rready)
        );

        assign icache_stall = imem_stall;

        always @(posedge clk or negedge rst) begin
            if (!rst) begin
                InstrF_D_nc <= 32'h00000013;
                PCF_D_nc <= 32'h00000000;
                pc_plus4F_D_nc <= 32'h00000000;
            end
            else if (FlushD) begin
                InstrF_D_nc <= 32'h00000013;
                PCF_D_nc <= 32'h00000000;
                pc_plus4F_D_nc <= 32'h00000000;
            end
            else if (!StallF) begin
                InstrF_D_nc <= InstrF_nc;
                pc_plus4F_D_nc <= pc_plus4F_nc;
                PCF_D_nc <= PCF_nc;
            end
        end

        assign InstrD    = (!rst) ? 32'h00000013 : InstrF_D_nc;
        assign PCD       = (!rst) ? 32'h00000000 : PCF_D_nc;
        assign pc_plus4D = (!rst) ? 32'h00000000 : pc_plus4F_D_nc;

        // ---- Memory Stage with Mem_ReadOnly (no cache) ----
        wire [31:0] ReadDataM_nc;
        wire mem_read_nc = ResultSrcM[0];
        wire dmem_stall;

        Mem_ReadOnly #(
            .ADDR_WIDTH(32), .DATA_WIDTH(32), .LINE_SIZE(4)
        ) dmem_if (
            .clk(clk), .rst_n(rst),
            .cpu_req(mem_read_nc), .cpu_addr(ALUResultM),
            .cpu_rdata(ReadDataM_nc), .cpu_stall(dmem_stall),
            .M_AXI_ARID(dmem_arid), .M_AXI_ARADDR(dmem_araddr),
            .M_AXI_ARLEN(dmem_arlen), .M_AXI_ARSIZE(dmem_arsize),
            .M_AXI_ARBURST(dmem_arburst), .M_AXI_ARVALID(dmem_arvalid),
            .M_AXI_ARREADY(dmem_arready),
            .M_AXI_RID(dmem_rid), .M_AXI_RDATA(dmem_rdata),
            .M_AXI_RRESP(dmem_rresp), .M_AXI_RLAST(dmem_rlast),
            .M_AXI_RVALID(dmem_rvalid), .M_AXI_RREADY(dmem_rready)
        );

        assign dcache_stall = mem_read_nc ? dmem_stall : 1'b0;

        // MEM/WB Pipeline Register (no-cache mode)
        reg RegwriteM_W_nc;
        reg [1:0] ResultSrcM_W_nc;
        reg [4:0] RdM_W_nc;
        reg [31:0] ALUResultM_W_nc, ReadDataM_W_nc, pc_plus4M_W_nc;

        always @(posedge clk or negedge rst) begin
            if (!rst) begin
                RegwriteM_W_nc <= 1'b0; ResultSrcM_W_nc <= 2'b00;
                RdM_W_nc <= 5'b0; ALUResultM_W_nc <= 32'h0;
                pc_plus4M_W_nc <= 32'h0; ReadDataM_W_nc <= 32'h0;
            end
            else if (!dcache_stall) begin
                RegwriteM_W_nc <= RegwriteM;
                ResultSrcM_W_nc <= ResultSrcM;
                RdM_W_nc <= RdM;
                ALUResultM_W_nc <= ALUResultM;
                pc_plus4M_W_nc <= pc_plus4M;
                ReadDataM_W_nc <= ReadDataM_nc;
            end
        end

        assign RegwriteW  = (!rst) ? 1'b0 : RegwriteM_W_nc;
        assign ResultSrcW  = (!rst) ? 2'b00 : ResultSrcM_W_nc;
        assign RdW         = (!rst) ? 5'b0 : RdM_W_nc;
        assign ALUResultW  = (!rst) ? 32'h0 : ALUResultM_W_nc;
        assign pc_plus4W   = (!rst) ? 32'h0 : pc_plus4M_W_nc;
        assign ReadDataW   = (!rst) ? 32'h0 : ReadDataM_W_nc;

        // ---- Instruction Main Memory (AXI4-Full Slave) ----
        Main_Memory #(
            .ADDR_WIDTH(32), .LINE_SIZE(4),
            .MEM_DEPTH(4096), .LATENCY(10)
        ) i_mem (
            .clk(clk), .rst_n(rst),
            .S_AXI_AWID(4'b0), .S_AXI_AWADDR(32'b0),
            .S_AXI_AWLEN(8'b0), .S_AXI_AWSIZE(3'b0),
            .S_AXI_AWBURST(2'b0), .S_AXI_AWVALID(1'b0),
            .S_AXI_AWREADY(),
            .S_AXI_WDATA(128'b0), .S_AXI_WSTRB(16'b0),
            .S_AXI_WLAST(1'b0), .S_AXI_WVALID(1'b0), .S_AXI_WREADY(),
            .S_AXI_BID(), .S_AXI_BRESP(), .S_AXI_BVALID(),
            .S_AXI_BREADY(1'b0),
            .S_AXI_ARID(imem_arid), .S_AXI_ARADDR(imem_araddr),
            .S_AXI_ARLEN(imem_arlen), .S_AXI_ARSIZE(imem_arsize),
            .S_AXI_ARBURST(imem_arburst), .S_AXI_ARVALID(imem_arvalid),
            .S_AXI_ARREADY(imem_arready),
            .S_AXI_RID(imem_rid), .S_AXI_RDATA(imem_rdata),
            .S_AXI_RRESP(imem_rresp), .S_AXI_RLAST(imem_rlast),
            .S_AXI_RVALID(imem_rvalid), .S_AXI_RREADY(imem_rready)
        );

        // ---- Data Main Memory (AXI4-Full Slave) ----
        Main_Memory #(
            .ADDR_WIDTH(32), .LINE_SIZE(4),
            .MEM_DEPTH(4096), .LATENCY(10)
        ) d_mem (
            .clk(clk), .rst_n(rst),
            .S_AXI_AWID(4'b0), .S_AXI_AWADDR(32'b0),
            .S_AXI_AWLEN(8'b0), .S_AXI_AWSIZE(3'b0),
            .S_AXI_AWBURST(2'b0), .S_AXI_AWVALID(1'b0),
            .S_AXI_AWREADY(),
            .S_AXI_WDATA(128'b0), .S_AXI_WSTRB(16'b0),
            .S_AXI_WLAST(1'b0), .S_AXI_WVALID(1'b0), .S_AXI_WREADY(),
            .S_AXI_BID(), .S_AXI_BRESP(), .S_AXI_BVALID(),
            .S_AXI_BREADY(1'b0),
            .S_AXI_ARID(dmem_arid), .S_AXI_ARADDR(dmem_araddr),
            .S_AXI_ARLEN(dmem_arlen), .S_AXI_ARSIZE(dmem_arsize),
            .S_AXI_ARBURST(dmem_arburst), .S_AXI_ARVALID(dmem_arvalid),
            .S_AXI_ARREADY(dmem_arready),
            .S_AXI_RID(dmem_rid), .S_AXI_RDATA(dmem_rdata),
            .S_AXI_RRESP(dmem_rresp), .S_AXI_RLAST(dmem_rlast),
            .S_AXI_RVALID(dmem_rvalid), .S_AXI_RREADY(dmem_rready)
        );

    end
    endgenerate

endmodule
`endif