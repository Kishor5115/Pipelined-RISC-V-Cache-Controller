`ifndef EXECUTE_CYCLE_V
`define EXECUTE_CYCLE_V

// =============================================================================
//? Execute_cycle.v — Instruction Execute Stage with Branch Condition Handling
// =============================================================================
// - Takes control signals and operands from Decode stage, performs ALU operations
// - Determines branch conditions for all branch types (BEQ, BNE, BLT,  BGE, BLTU, BGEU)
// - Outputs control signals and results for Memory stage
// - Supports forwarding for ALU operands to mitigate data hazards
// =============================================================================

module Execute_cycle(
    input wire clk,
    input wire rst,
    input wire RegwriteE,
    input wire [1:0] ResultSrcE,
    input wire ALUSrcE,
    input wire MemwriteE,
    input wire JumpE,
    input wire branchE,
    input wire [3:0] ALUControlE,
    input wire [2:0] funct3E,
    input wire [4:0] RdE,
    input wire [31:0] RD1E,
    input wire [31:0] RD2E,
    input wire [31:0] PCE,
    input wire [31:0] immExtE,
    input wire [31:0] pc_plus4E,
    input wire [1:0] ForwardAE,
    input wire [1:0] ForwardBE,
    input wire [31:0] ALUResultW,
    input wire [31:0] ResultW,
    input wire StallE,
    output wire PCSrcE,
    output wire ZeroE,
    output wire RegwriteM,
    output wire [1:0] ResultSrcM,
    output wire MemwriteM,
    output wire [31:0] ALUResultM,
    output wire [31:0] WriteDataM,
    output wire [4:0] RdM,
    output wire [31:0] pc_plus4M,
    output wire [31:0] PC_TargetE
);

    wire [31:0] SrcAE, SrcBE, ALUResultE, WriteDataE;
    wire branch_taken;

    wire [31:0] SrcA_Forwarded;
    assign SrcA_Forwarded = (ForwardAE == 2'b00) ? RD1E :
                            (ForwardAE == 2'b01) ? ResultW :
                            (ForwardAE == 2'b10) ? ALUResultW :
                            RD1E;

    wire [31:0] RD2E_Forwarded;
    assign RD2E_Forwarded = (ForwardBE == 2'b00) ? RD2E :
                            (ForwardBE == 2'b01) ? ResultW :
                            (ForwardBE == 2'b10) ? ALUResultW :
                            RD2E;

    assign SrcAE = SrcA_Forwarded;
    assign WriteDataE = RD2E_Forwarded;

    //==============================================================================
    //? ALU Source Mux: Select between register operand and immediate
    //==============================================================================
    mux muxaluE (
        .a(RD2E_Forwarded),
        .b(immExtE),
        .c(SrcBE),
        .sel(ALUSrcE)
    );

    //==============================================================================
    //? Branch Target Adder
    //==============================================================================
    PC_Adder target (
        .a(PCE),
        .b(immExtE),
        .c(PC_TargetE)
    );

    //==============================================================================
    //? ALU Instantiation
    //==============================================================================
    ALU ALUE (
        .A(SrcAE),
        .B(SrcBE),
        .Result(ALUResultE),
        .ALUControl(ALUControlE),
        .Zero(ZeroE)
    );

    // Determine branch conditions based on funct3 for all branch types
    reg branch_condition;
    always @(*) 
    begin
        if (branchE) 
        begin
            case (funct3E)
                3'b000: branch_condition = ZeroE;
                3'b001: branch_condition = ~ZeroE;
                3'b100: branch_condition = ALUResultE[0];
                3'b101: branch_condition = ~ALUResultE[0];
                3'b110: branch_condition = ALUResultE[0];
                3'b111: branch_condition = ~ALUResultE[0];
                default: branch_condition = 1'b0;
            endcase
        end 
        else 
        begin
            branch_condition = 1'b0;
        end
    end
    
    assign branch_taken = branch_condition & branchE;
    assign PCSrcE = JumpE | branch_taken;

    reg RegwriteE_M, MemwriteE_M;
    reg [1:0] ResultSrcE_M;
    reg [4:0] RdE_M;
    reg [31:0] ALUResultE_M, WriteDataE_M, pc_plus4E_M;


    //==============================================================================
    //? Pipeline Register Logic for Execute to Memory Stage
    //==============================================================================
    always @(posedge clk or negedge rst) 
    begin
        if (!rst) 
        begin
            RegwriteE_M <= 1'b0; ResultSrcE_M <= 2'b00;
            MemwriteE_M <= 1'b0; RdE_M <= 5'b0;
            ALUResultE_M <= 32'h0; WriteDataE_M <= 32'h0;
            pc_plus4E_M <= 32'h0;
        end
        else if (!StallE) 
        begin
            RegwriteE_M <= RegwriteE; ResultSrcE_M <= ResultSrcE;
            MemwriteE_M <= MemwriteE; RdE_M <= RdE;
            ALUResultE_M <= ALUResultE; WriteDataE_M <= WriteDataE;
            pc_plus4E_M <= pc_plus4E;
        end
    end

    assign RegwriteM = (!rst) ? 1'b0 : RegwriteE_M;
    assign ResultSrcM = (!rst) ? 2'b00 : ResultSrcE_M;
    assign MemwriteM = (!rst) ? 1'b0 : MemwriteE_M;
    assign RdM = (!rst) ? 5'b0 : RdE_M;
    assign ALUResultM = (!rst) ? 32'h0 : ALUResultE_M;
    assign WriteDataM = (!rst) ? 32'h0 : WriteDataE_M;
    assign pc_plus4M = (!rst) ? 32'h0 : pc_plus4E_M;

endmodule
`endif
