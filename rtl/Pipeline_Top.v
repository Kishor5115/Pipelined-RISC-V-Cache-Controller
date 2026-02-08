// RISC-V 5-Stage Pipelined Processor Top Module
// With 2-Level Cache Controller and Branch Prediction

`include "Fetch_cycle.v"
`include "Decode_cycle.v"
`include "Execute_cycle.v"
`include "Memory_cycle.v"
`include "WriteBack_cycle.v"
`include "Hazard_unit.v"
`include "Branch_Predictor.v"

module Pipeline_Top(clk, clk_cc, rst);

    input clk, clk_cc, rst;

    // ============================================================
    // Pipeline Stage Signals
    // ============================================================
    
    // Fetch → Decode
    wire [31:0] PCD, InstrD, pc_plus4D;
    
    // Decode → Execute
    wire RegwriteE, MemwriteE, JumpE, branchE, ALUSrcE;
    wire [1:0] ResultSrcE;
    wire [3:0] ALUControlE;
    wire [4:0] RdE, Rs1E, Rs2E;
    wire [2:0] funct3E;
    wire [31:0] RD1E, RD2E, immExtE, PCE, pc_plus4E;
    
    // Execute → Memory
    wire PCSrcE;
    wire RegwriteM, MemwriteM;
    wire [1:0] ResultSrcM;
    wire [4:0] RdM;
    wire [31:0] PC_TargetE, ALUResultM, WriteDataM, pc_plus4M;
    
    // Memory → WriteBack
    wire RegwriteW;
    wire [1:0] ResultSrcW;
    wire [4:0] RdW;
    wire [31:0] ALUResultW, ReadDataW, pc_plus4W, ResultW;
    
    // ============================================================
    // Hazard and Branch Prediction Signals
    // ============================================================
    wire [1:0] ForwardAE, ForwardBE;
    wire StallF, StallD, StallE;
    wire FlushD, FlushE;
    wire cache_wait;
    
    // Branch prediction signals
    wire predict_taken_F, btb_hit;
    wire [31:0] predict_target_F;
    wire branch_taken_E;
    wire ZeroE;  // ALU Zero flag output (used by Execute_cycle internally)
    
    // Pipeline registers to carry prediction through stages
    reg predict_taken_D, predict_taken_E_reg;
    
    // Branch outcome - use PCSrcE which handles all branch types correctly
    assign branch_taken_E = PCSrcE;
    
    // ============================================================
    // Branch Predictor
    // ============================================================
    Branch_Predictor #(
        .BTB_SIZE(64),
        .BHT_SIZE(256)
    ) branch_pred (
        .clk(clk),
        .rst(rst),
        .pc_F(PCD),  // Using PCD as proxy for PC_F
        .predict_taken(predict_taken_F),
        .predict_target(predict_target_F),
        .btb_hit(btb_hit),
        .branch_E(branchE),
        .jump_E(JumpE),
        .branch_taken_E(branch_taken_E),
        .pc_E(PCE),
        .target_E(PC_TargetE)
    );
    
    // Pipeline prediction through stages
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
    
    // ============================================================
    // Fetch Stage
    // ============================================================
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
        .predict_taken(1'b0),     // TEMP: Disable prediction (always predict not-taken)
        .predict_target(32'd0)
    );

    // ============================================================
    // Decode Stage
    // ============================================================
    Decode_cycle Decode_cycle (
        .clk(clk),
        .rst(rst),
        .PCD(PCD),
        .pc_plus4D(pc_plus4D),
        .InstrD(InstrD),
        .RegwriteW(RegwriteW),
        .RdW(RdW),
        .ResultW(ResultW),
        .RegwriteE(RegwriteE),
        .MemwriteE(MemwriteE),
        .ResultSrcE(ResultSrcE),
        .JumpE(JumpE),
        .branchE(branchE),
        .ALUControlE(ALUControlE),
        .ALUSrcE(ALUSrcE),
        .RD1E(RD1E),
        .RD2E(RD2E),
        .immExtE(immExtE),
        .PCE(PCE),
        .RdE(RdE),
        .pc_plus4E(pc_plus4E),
        .Rs1E(Rs1E),
        .Rs2E(Rs2E),
        .funct3E(funct3E),
        .StallD(StallD),
        .FlushE(FlushE)
    );

    // ============================================================
    // Execute Stage
    // ============================================================
    Execute_cycle Execute_cycle (
        .clk(clk),
        .rst(rst),
        .RegwriteE(RegwriteE),
        .ResultSrcE(ResultSrcE),
        .ALUSrcE(ALUSrcE),
        .MemwriteE(MemwriteE),
        .JumpE(JumpE),
        .branchE(branchE),
        .ALUControlE(ALUControlE),
        .funct3E(funct3E),
        .ALUResultW(ALUResultM),  // FIXED: Forward from MEM stage (was incorrectly named)
        .RdE(RdE),
        .RD1E(RD1E),
        .RD2E(RD2E),
        .PCE(PCE),
        .immExtE(immExtE),
        .pc_plus4E(pc_plus4E),
        .PCSrcE(PCSrcE),
        .RegwriteM(RegwriteM),
        .ResultSrcM(ResultSrcM),
        .MemwriteM(MemwriteM),
        .ALUResultM(ALUResultM),
        .WriteDataM(WriteDataM),
        .RdM(RdM),
        .pc_plus4M(pc_plus4M),
        .PC_TargetE(PC_TargetE),
        .ForwardAE(ForwardAE),
        .ForwardBE(ForwardBE),
        .ResultW(ResultW),
        .StallE(StallE),
        .ZeroE(ZeroE)
    );

    // ============================================================
    // Memory Stage
    // ============================================================
    Memory_cycle Memory_cycle (
        .clk(clk),
        .clk_cc(clk_cc),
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
        .CacheWait(cache_wait)
    );

    // ============================================================
    // WriteBack Stage
    // ============================================================
    WriteBack_cycle WriteBack_cycle (
        .clk(clk),
        .rst(rst),
        .RegwriteW(RegwriteW),
        .ResultSrcW(ResultSrcW),
        .ALUResultW(ALUResultW),
        .ReadDataW(ReadDataW),
        .RdW(RdW),
        .pc_plus4W(pc_plus4W),
        .ResultW(ResultW)
    );

    // ============================================================
    // Hazard Detection and Forwarding Unit
    // ============================================================
    Hazard_unit Hazard (
        .rst(rst),
        .RegwriteM(RegwriteM),
        .RegwriteW(RegwriteW),
        .RdM(RdM),
        .RdW(RdW),
        .Rs1E(Rs1E),
        .Rs2E(Rs2E),
        .CacheWait(cache_wait),
        .branch_E(branchE),
        .jump_E(JumpE),
        .predict_taken_E(predict_taken_E_reg),
        .branch_taken_E(branch_taken_E),
        .ResultSrcE_0(ResultSrcE[0]),
        .RdE(RdE),
        .Rs1D(InstrD[19:15]),
        .Rs2D(InstrD[24:20]),
        .ForwardAE(ForwardAE),
        .ForwardBE(ForwardBE),
        .StallF(StallF),
        .StallD(StallD),
        .StallE(StallE),
        .FlushD(FlushD),
        .FlushE(FlushE)
    );

endmodule