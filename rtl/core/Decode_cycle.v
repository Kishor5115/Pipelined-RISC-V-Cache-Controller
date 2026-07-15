`ifndef DECODE_CYCLE_V
`define DECODE_CYCLE_V

// ===============================================================================================================
//? Decode_cycle.v — Instruction Decode Stage with Flush Support for Branch Misprediction
// ===============================================================================================================
// - Takes inputs from Fetch stage and outputs control signals and operands for Execute stage
// - FlushE signal used to clear pipeline registers on branch misprediction
// - Supports forwarding of register values from Writeback stage for hazard mitigation
// - Outputs: RegwriteE, MemwriteE, ALUControlE, ALUSrcE, RD1E, RD2E, immExtE, PCE, RdE, Rs1E, Rs2E, funct3E
// ===============================================================================================================


module Decode_cycle(
    input wire clk,
    input wire rst,
    input wire [31:0] PCD,
    input wire [31:0] pc_plus4D,
    input wire [31:0] InstrD,
    input wire RegwriteW,
    input wire [4:0] RdW,
    input wire [31:0] ResultW,
    input wire StallD,
    input wire FlushE,
    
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
    output wire [2:0] funct3E
);

    wire RegwriteD, MemwriteD, JumpD, branchD, ALUSrcD;
    wire [1:0] ImmSrcD, ResultSrcD;
    wire [3:0] ALUControlD;
    wire [31:0] RD1D, RD2D, immExtD;
    wire [4:0] RdD, Rs1D, Rs2D;
    
    assign RdD = InstrD[11:7];
    assign Rs1D = InstrD[19:15];
    assign Rs2D = InstrD[24:20];

    reg RegwriteD_E, MemwriteD_E, JumpD_E, branchD_E, ALUSrcD_E;
    reg [1:0] ResultSrcD_E;
    reg [3:0] ALUControlD_E;
    reg [31:0] RD1D_E, RD2D_E, PCD_E, immExtD_E, pc_plus4D_E;
    reg [4:0] RdD_E, Rs1D_E, Rs2D_E;
    reg [2:0] funct3D_E;

    //==============================================================================
    //? Control Unit Instantiation
    //==============================================================================
    control_unit_top control_unit_top (
        .op(InstrD[6:0]),
        .Zero(1'b0),
        .RegWrite(RegwriteD),
        .Memwrite(MemwriteD),
        .ResultSrc(ResultSrcD),
        .ALUSrc(ALUSrcD),
        .PCSrc(),
        .ImmSrc(ImmSrcD),
        .branch(branchD),
        .Jump(JumpD),
        .funct3(InstrD[14:12]),
        .funct7(InstrD[31:25]),
        .ALUControl(ALUControlD)
    );

    //==============================================================================
    //? Register File Instantiation
    //==============================================================================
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

    //==============================================================================
    //? Immediate Generator Instantiation
    //==============================================================================
    Sign_Extend Sign_Extend (
        .in(InstrD),
        .imm_ext(immExtD),
        .ImmSrc(ImmSrcD)
    );

    //==============================================================================
    //? Pipeline Register Logic with Flush Support
    //==============================================================================
    always @(posedge clk or negedge rst) 
    begin
        if (!rst) 
        begin
            RegwriteD_E <= 1'b0; ALUControlD_E <= 4'b0000;
            MemwriteD_E <= 1'b0; ResultSrcD_E <= 2'b00;
            JumpD_E <= 1'b0; branchD_E <= 1'b0; ALUSrcD_E <= 1'b0;
            RD1D_E <= 32'h0; RD2D_E <= 32'h0; PCD_E <= 32'h0;
            immExtD_E <= 32'h0; pc_plus4D_E <= 32'h0;
            RdD_E <= 5'b0; Rs1D_E <= 5'b0; Rs2D_E <= 5'b0;
            funct3D_E <= 3'b0;
        end
        else if (FlushE) 
        begin
            RegwriteD_E <= 1'b0; ALUControlD_E <= 4'b0000;
            MemwriteD_E <= 1'b0; ResultSrcD_E <= 2'b00;
            JumpD_E <= 1'b0; branchD_E <= 1'b0; ALUSrcD_E <= 1'b0;
            RD1D_E <= 32'h0; RD2D_E <= 32'h0; PCD_E <= 32'h0;
            immExtD_E <= 32'h0; pc_plus4D_E <= 32'h0;
            RdD_E <= 5'b0; Rs1D_E <= 5'b0; Rs2D_E <= 5'b0;
            funct3D_E <= 3'b0;
        end
        else if (!StallD) 
        begin
            RegwriteD_E <= RegwriteD; ALUControlD_E <= ALUControlD;
            MemwriteD_E <= MemwriteD; ResultSrcD_E <= ResultSrcD;
            JumpD_E <= JumpD; branchD_E <= branchD; ALUSrcD_E <= ALUSrcD;
            RD1D_E <= RD1D; RD2D_E <= RD2D; PCD_E <= PCD;
            immExtD_E <= immExtD; pc_plus4D_E <= pc_plus4D;
            RdD_E <= RdD; Rs1D_E <= Rs1D; Rs2D_E <= Rs2D;
            funct3D_E <= InstrD[14:12];
        end
    end

    assign RegwriteE = (!rst) ? 1'b0 : RegwriteD_E;
    assign MemwriteE = (!rst) ? 1'b0 : MemwriteD_E;
    assign ALUControlE = (!rst) ? 4'b0000 : ALUControlD_E;
    assign ResultSrcE = (!rst) ? 2'b00 : ResultSrcD_E;
    assign JumpE = (!rst) ? 1'b0 : JumpD_E;
    assign branchE = (!rst) ? 1'b0 : branchD_E;
    assign ALUSrcE = (!rst) ? 1'b0 : ALUSrcD_E;
    assign RD1E = (!rst) ? 32'h0 : RD1D_E;
    assign RD2E = (!rst) ? 32'h0 : RD2D_E;
    assign PCE = (!rst) ? 32'h0 : PCD_E;
    assign immExtE = (!rst) ? 32'h0 : immExtD_E;
    assign pc_plus4E = (!rst) ? 32'h0 : pc_plus4D_E;
    assign RdE = (!rst) ? 5'b0 : RdD_E;
    assign Rs1E = (!rst) ? 5'b0 : Rs1D_E;
    assign Rs2E = (!rst) ? 5'b0 : Rs2D_E;
    assign funct3E = (!rst) ? 3'b0 : funct3D_E;

endmodule
`endif
