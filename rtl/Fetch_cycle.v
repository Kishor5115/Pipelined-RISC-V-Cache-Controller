// Fetch Cycle - Instruction Fetch Stage
// With branch prediction support

`include "mux.v"
`include "program_counter.v"
`include "Instruction_Memory.v"
`include "pc_adder.v"

module Fetch_cycle(
    input wire clk,
    input wire rst,
    input wire PCSrcE,               // Branch/Jump taken from Execute stage
    input wire [31:0] PC_TargetE,    // Branch target from Execute stage
    input wire StallF,               // Stall signal from hazard unit
    input wire FlushD,               // Flush Decode stage (misprediction)
    input wire predict_taken,        // Branch prediction: taken
    input wire [31:0] predict_target,// Predicted branch target
    output wire [31:0] PCD,          // PC to Decode stage
    output wire [31:0] InstrD,       // Instruction to Decode stage
    output wire [31:0] pc_plus4D     // PC+4 to Decode stage
);

    wire [31:0] PC_F, PCF, pc_plus4F, InstrF;
    wire [31:0] PC_next_predicted;
    
    reg [31:0] InstrF_D, PCF_D, pc_plus4F_D;

    // PC+4 calculation
    PC_Adder pc_adderF (
        .a(PCF),
        .b(32'h00000004),
        .c(pc_plus4F)
    );
    
    // Next PC selection with branch prediction
    // Priority: 1. Misprediction correction (PCSrcE)
    //           2. Prediction taken
    //           3. PC+4 (sequential)
    assign PC_next_predicted = predict_taken ? predict_target : pc_plus4F;
    
    // Final PC mux: override with actual target on misprediction
    mux PC_Mux (
        .a(PC_next_predicted),  // Normal flow (possibly predicted)
        .b(PC_TargetE),         // Correction on misprediction
        .c(PC_F),
        .sel(PCSrcE)            // 1 when actual branch/jump taken
    );

    // Program Counter register
    P_C program_counter (
        .clk(clk),
        .rst(rst),
        .PC(PCF),
        .PCNext(PC_F),
        .en(~StallF)
    );

    // Instruction Memory
    instr_Mem INSTR_MEM (
        .A(PCF),
        .Instr(InstrF),
        .rst(rst)
    );

    // IF/ID Pipeline Register
    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            InstrF_D <= 32'h00000013;    // NOP (addi x0, x0, 0)
            PCF_D <= 32'h00000000;
            pc_plus4F_D <= 32'h00000000;
        end
        else if (FlushD) begin
            // Insert NOP on flush (misprediction)
            InstrF_D <= 32'h00000013;    // NOP
            PCF_D <= 32'h00000000;
            pc_plus4F_D <= 32'h00000000;
        end
        else if (!StallF) begin
            InstrF_D <= InstrF;
            pc_plus4F_D <= pc_plus4F;
            PCF_D <= PCF;
        end
        // If stalled, hold current values
    end

    // Output assignments
    assign InstrD = (!rst) ? 32'h00000013 : InstrF_D;
    assign PCD = (!rst) ? 32'h00000000 : PCF_D;
    assign pc_plus4D = (!rst) ? 32'h00000000 : pc_plus4F_D;

endmodule