// Decode Cycle - Instruction Decode Stage
// With flush support for branch misprediction

`include "control_unit_top.v"
`include "Register_files.v"
`include "sign_extend.v"

module Decode_cycle(
    input wire clk,
    input wire rst,
    input wire [31:0] PCD,           // PC from Fetch
    input wire [31:0] pc_plus4D,     // PC+4 from Fetch
    input wire [31:0] InstrD,        // Instruction from Fetch
    input wire RegwriteW,            // Register write enable from WB
    input wire [4:0] RdW,            // Destination register from WB
    input wire [31:0] ResultW,       // Write data from WB
    input wire StallD,               // Stall signal from hazard unit
    input wire FlushE,               // Flush Execute stage
    
    // Outputs to Execute stage
    output wire RegwriteE,
    output wire MemwriteE,
    output wire [1:0] ResultSrcE,
    output wire JumpE,
    output wire branchE,
    output wire [3:0] ALUControlE,
    output wire ALUSrcE,
    output wire [31:0] RD1E,
    output wire [31:0] RD2E,
    output wire [31:0] immExtE,
    output wire [31:0] PCE,
    output wire [4:0] RdE,
    output wire [31:0] pc_plus4E,
    output wire [4:0] Rs1E,
    output wire [4:0] Rs2E,
    output wire [2:0] funct3E        // NEW: funct3 for branch type
);

    // Control signals from decoder
    wire RegwriteD, MemwriteD, JumpD, branchD, ALUSrcD;
    wire [1:0] ImmSrcD, ResultSrcD;
    wire [3:0] ALUControlD;
    wire [31:0] RD1D, RD2D, immExtD;
    wire [4:0] RdD, Rs1D, Rs2D;
    
    // Extract register addresses from instruction
    assign RdD = InstrD[11:7];
    assign Rs1D = InstrD[19:15];
    assign Rs2D = InstrD[24:20];

    // ID/EX Pipeline registers
    reg RegwriteD_E, MemwriteD_E, JumpD_E, branchD_E, ALUSrcD_E;
    reg [1:0] ResultSrcD_E;
    reg [3:0] ALUControlD_E;
    reg [31:0] RD1D_E, RD2D_E, PCD_E, immExtD_E, pc_plus4D_E;
    reg [4:0] RdD_E, Rs1D_E, Rs2D_E;
    reg [2:0] funct3D_E;

    // Control Unit
    control_unit_top control_unit_top (
        .op(InstrD[6:0]),
        .Zero(1'b0),  // Not used in decode
        .RegWrite(RegwriteD),
        .Memwrite(MemwriteD),
        .ResultSrc(ResultSrcD),
        .ALUSrc(ALUSrcD),
        .PCSrc(),     // Not used here
        .ImmSrc(ImmSrcD),
        .branch(branchD),
        .Jump(JumpD),
        .funct3(InstrD[14:12]),
        .funct7(InstrD[31:25]),
        .ALUControl(ALUControlD)
    );

    // Register File
    Reg_file Register_file (
        .clk(clk),
        .A1(InstrD[19:15]),
        .A2(InstrD[24:20]),
        .A3(RdW),
        .WE3(RegwriteW),
        .WD3(ResultW),
        .rst(rst),
        .RD1(RD1D),
        .RD2(RD2D)
    );

    // Sign Extension
    Sign_Extend Sign_Extend (
        .in(InstrD),
        .imm_ext(immExtD),
        .ImmSrc(ImmSrcD)
    );

    // ID/EX Pipeline Register
    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            // Reset all registers
            RegwriteD_E <= 1'b0;
            ALUControlD_E <= 4'b0000;
            MemwriteD_E <= 1'b0;
            ResultSrcD_E <= 2'b00;
            JumpD_E <= 1'b0;
            branchD_E <= 1'b0;
            ALUSrcD_E <= 1'b0;
            RD1D_E <= 32'h00000000;
            RD2D_E <= 32'h00000000;
            PCD_E <= 32'h00000000;
            immExtD_E <= 32'h00000000;
            pc_plus4D_E <= 32'h00000000;
            RdD_E <= 5'b00000;
            Rs1D_E <= 5'b00000;
            Rs2D_E <= 5'b00000;
            funct3D_E <= 3'b000;
        end
        else if (FlushE) begin
            // Flush: Insert bubble (NOP-like state)
            RegwriteD_E <= 1'b0;
            ALUControlD_E <= 4'b0000;
            MemwriteD_E <= 1'b0;
            ResultSrcD_E <= 2'b00;
            JumpD_E <= 1'b0;
            branchD_E <= 1'b0;
            ALUSrcD_E <= 1'b0;
            RD1D_E <= 32'h00000000;
            RD2D_E <= 32'h00000000;
            PCD_E <= 32'h00000000;
            immExtD_E <= 32'h00000000;
            pc_plus4D_E <= 32'h00000000;
            RdD_E <= 5'b00000;
            Rs1D_E <= 5'b00000;
            Rs2D_E <= 5'b00000;
            funct3D_E <= 3'b000;
        end
        else if (!StallD) begin
            // Normal operation
            RegwriteD_E <= RegwriteD;
            ALUControlD_E <= ALUControlD;
            MemwriteD_E <= MemwriteD;
            ResultSrcD_E <= ResultSrcD;
            JumpD_E <= JumpD;
            branchD_E <= branchD;
            ALUSrcD_E <= ALUSrcD;
            RD1D_E <= RD1D;
            RD2D_E <= RD2D;
            PCD_E <= PCD;
            immExtD_E <= immExtD;
            pc_plus4D_E <= pc_plus4D;
            RdD_E <= RdD;
            Rs1D_E <= Rs1D;
            Rs2D_E <= Rs2D;
            funct3D_E <= InstrD[14:12];
        end
        // If stalled (and not flushed), hold current values
    end

    // Output assignments
    assign RegwriteE = (!rst) ? 1'b0 : RegwriteD_E;
    assign MemwriteE = (!rst) ? 1'b0 : MemwriteD_E;
    assign ALUControlE = (!rst) ? 4'b0000 : ALUControlD_E;
    assign ResultSrcE = (!rst) ? 2'b00 : ResultSrcD_E;
    assign JumpE = (!rst) ? 1'b0 : JumpD_E;
    assign branchE = (!rst) ? 1'b0 : branchD_E;
    assign ALUSrcE = (!rst) ? 1'b0 : ALUSrcD_E;
    assign RD1E = (!rst) ? 32'h00000000 : RD1D_E;
    assign RD2E = (!rst) ? 32'h00000000 : RD2D_E;
    assign PCE = (!rst) ? 32'h00000000 : PCD_E;
    assign immExtE = (!rst) ? 32'h00000000 : immExtD_E;
    assign pc_plus4E = (!rst) ? 32'h00000000 : pc_plus4D_E;
    assign RdE = (!rst) ? 5'b00000 : RdD_E;
    assign Rs1E = (!rst) ? 5'b00000 : Rs1D_E;
    assign Rs2E = (!rst) ? 5'b00000 : Rs2D_E;
    assign funct3E = (!rst) ? 3'b000 : funct3D_E;

endmodule