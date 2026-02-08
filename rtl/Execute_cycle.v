// Execute Cycle - Instruction Execute Stage
// With proper branch condition handling for all branch types

`include "mux.v"
`include "pc_adder.v"
`include "alu.v"

module Execute_cycle(
    input wire clk,
    input wire rst,
    
    // Control signals from Decode
    input wire RegwriteE,
    input wire [1:0] ResultSrcE,
    input wire ALUSrcE,
    input wire MemwriteE,
    input wire JumpE,
    input wire branchE,
    input wire [3:0] ALUControlE,
    input wire [2:0] funct3E,         // NEW: funct3 for branch type
    
    // Data from Decode
    input wire [4:0] RdE,
    input wire [31:0] RD1E,
    input wire [31:0] RD2E,
    input wire [31:0] PCE,
    input wire [31:0] immExtE,
    input wire [31:0] pc_plus4E,
    
    // Forwarding inputs
    input wire [1:0] ForwardAE,
    input wire [1:0] ForwardBE,
    input wire [31:0] ALUResultW,    // Forward from MEM stage result
    input wire [31:0] ResultW,       // Forward from WB stage result
    
    // Stall signal
    input wire StallE,
    
    // Outputs
    output wire PCSrcE,              // Branch/Jump taken
    output wire ZeroE,               // ALU Zero flag
    output wire RegwriteM,
    output wire [1:0] ResultSrcM,
    output wire MemwriteM,
    output wire [31:0] ALUResultM,
    output wire [31:0] WriteDataM,
    output wire [4:0] RdM,
    output wire [31:0] pc_plus4M,
    output wire [31:0] PC_TargetE    // Branch target address
);

    wire [31:0] SrcAE, SrcBE, ALUResultE, WriteDataE;
    wire branch_taken;

    // ============================================================
    // Forwarding Multiplexers
    // ============================================================
    
    // Forward to SrcA (Rs1)
    wire [31:0] SrcA_Forwarded;
    assign SrcA_Forwarded = (ForwardAE == 2'b00) ? RD1E :
                            (ForwardAE == 2'b01) ? ResultW :
                            (ForwardAE == 2'b10) ? ALUResultW :
                            RD1E;

    // Forward to SrcB/WriteData (Rs2)
    wire [31:0] RD2E_Forwarded;
    assign RD2E_Forwarded = (ForwardBE == 2'b00) ? RD2E :
                            (ForwardBE == 2'b01) ? ResultW :
                            (ForwardBE == 2'b10) ? ALUResultW :
                            RD2E;

    assign SrcAE = SrcA_Forwarded;
    assign WriteDataE = RD2E_Forwarded;

    // ============================================================
    // ALU Source B Mux (immediate vs register)
    // ============================================================
    mux muxaluE (
        .a(RD2E_Forwarded),
        .b(immExtE),
        .c(SrcBE),
        .sel(ALUSrcE)
    );

    // ============================================================
    // Branch Target Calculation
    // ============================================================
    PC_Adder target (
        .a(PCE),
        .b(immExtE),
        .c(PC_TargetE)
    );

    // ============================================================
    // ALU
    // ============================================================
    ALU ALUE (
        .A(SrcAE),
        .B(SrcBE),
        .Result(ALUResultE),
        .ALUControl(ALUControlE),
        .Zero(ZeroE)
    );

    // ============================================================
    // Branch Decision Logic - Handle ALL branch types
    // For BEQ/BNE: ALU does SUB, check Zero flag
    // For BLT/BGE/BLTU/BGEU: ALU does SLT/SLTU, check Result[0]
    // ============================================================
    reg branch_condition;
    always @(*) begin
        if (branchE) begin
            case (funct3E)
                3'b000: branch_condition = ZeroE;           // BEQ: taken if equal (Zero=1)
                3'b001: branch_condition = ~ZeroE;          // BNE: taken if not equal (Zero=0)
                3'b100: branch_condition = ALUResultE[0];   // BLT: taken if rs1 < rs2 (SLT=1)
                3'b101: branch_condition = ~ALUResultE[0];  // BGE: taken if rs1 >= rs2 (SLT=0)
                3'b110: branch_condition = ALUResultE[0];   // BLTU: taken if rs1 < rs2 unsigned
                3'b111: branch_condition = ~ALUResultE[0];  // BGEU: taken if rs1 >= rs2 unsigned
                default: branch_condition = 1'b0;
            endcase
        end else begin
            branch_condition = 1'b0;
        end
    end
    
    assign branch_taken = branch_condition & branchE;
    assign PCSrcE = JumpE | branch_taken;

    // ============================================================
    // EX/MEM Pipeline Register
    // ============================================================
    reg RegwriteE_M, MemwriteE_M;
    reg [1:0] ResultSrcE_M;
    reg [4:0] RdE_M;
    reg [31:0] ALUResultE_M, WriteDataE_M, pc_plus4E_M;

    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            RegwriteE_M <= 1'b0;
            ResultSrcE_M <= 2'b00;
            MemwriteE_M <= 1'b0;
            RdE_M <= 5'b00000;
            ALUResultE_M <= 32'h00000000;
            WriteDataE_M <= 32'h00000000;
            pc_plus4E_M <= 32'h00000000;
        end
        else if (!StallE) begin
            RegwriteE_M <= RegwriteE;
            ResultSrcE_M <= ResultSrcE;
            MemwriteE_M <= MemwriteE;
            RdE_M <= RdE;
            ALUResultE_M <= ALUResultE;
            WriteDataE_M <= WriteDataE;
            pc_plus4E_M <= pc_plus4E;
        end
    end

    // Output assignments
    assign RegwriteM = (!rst) ? 1'b0 : RegwriteE_M;
    assign ResultSrcM = (!rst) ? 2'b00 : ResultSrcE_M;
    assign MemwriteM = (!rst) ? 1'b0 : MemwriteE_M;
    assign RdM = (!rst) ? 5'b00000 : RdE_M;
    assign ALUResultM = (!rst) ? 32'h00000000 : ALUResultE_M;
    assign WriteDataM = (!rst) ? 32'h00000000 : WriteDataE_M;
    assign pc_plus4M = (!rst) ? 32'h00000000 : pc_plus4E_M;

endmodule