// Hazard Detection and Forwarding Unit
// Handles data hazards, control hazards, and cache stalls

module Hazard_unit(
    input wire rst,
    
    // Register write signals from later stages
    input wire RegwriteM,
    input wire RegwriteW,
    input wire [4:0] RdM,
    input wire [4:0] RdW,
    
    // Source registers from Execute stage
    input wire [4:0] Rs1E,
    input wire [4:0] Rs2E,
    
    // Cache stall signal
    input wire CacheWait,
    
    // Branch prediction signals
    input wire branch_E,              // Branch instruction in Execute
    input wire jump_E,                // Jump instruction in Execute
    input wire predict_taken_E,       // Prediction made in Fetch (pipelined to Execute)
    input wire branch_taken_E,        // Actual branch outcome
    
    // Load-use hazard detection
    input wire ResultSrcE_0,          // ResultSrcE[0] - indicates load instruction
    input wire [4:0] RdE,             // Destination register in Execute
    input wire [4:0] Rs1D,            // Source register 1 in Decode
    input wire [4:0] Rs2D,            // Source register 2 in Decode
    
    // Forwarding outputs
    output wire [1:0] ForwardAE,
    output wire [1:0] ForwardBE,
    
    // Pipeline control outputs
    output wire StallF,
    output wire StallD,
    output wire StallE,
    output wire FlushD,               // Flush Decode stage
    output wire FlushE                // Flush Execute stage
);

    // ============================================================
    // Load-Use Hazard Detection
    // Stall when a load is followed immediately by an instruction
    // that uses the loaded value
    // ============================================================
    wire load_use_hazard;
    assign load_use_hazard = ResultSrcE_0 && 
                             ((Rs1D == RdE) || (Rs2D == RdE)) && 
                             (RdE != 5'b00000);

    // ============================================================
    // Branch Misprediction Detection
    // Flush pipeline when prediction was wrong
    // ============================================================
    wire branch_misprediction;
    assign branch_misprediction = (branch_E && (predict_taken_E != branch_taken_E)) ||
                                   (jump_E && !predict_taken_E);  // Jump not predicted

    // ============================================================
    // Stall Logic
    // Priority: Cache stall > Load-use stall
    // ============================================================
    assign StallF = CacheWait || load_use_hazard;
    assign StallD = CacheWait || load_use_hazard;
    assign StallE = CacheWait;

    // ============================================================
    // Flush Logic
    // Flush on branch misprediction to squash wrong-path instructions
    // ============================================================
    assign FlushD = branch_misprediction && !CacheWait;
    assign FlushE = (branch_misprediction || load_use_hazard) && !CacheWait;

    // ============================================================
    // Data Forwarding Logic
    // Forward from MEM stage (priority) or WB stage
    // ============================================================
    
    // Forward to Rs1 (SrcA)
    assign ForwardAE = (!rst) ? 2'b00 :
                       (RegwriteM && (RdM != 5'b00000) && (RdM == Rs1E)) ? 2'b10 :  // Forward from MEM
                       (RegwriteW && (RdW != 5'b00000) && (RdW == Rs1E)) ? 2'b01 :  // Forward from WB
                       2'b00;  // No forwarding

    // Forward to Rs2 (SrcB)
    assign ForwardBE = (!rst) ? 2'b00 :
                       (RegwriteM && (RdM != 5'b00000) && (RdM == Rs2E)) ? 2'b10 :  // Forward from MEM
                       (RegwriteW && (RdW != 5'b00000) && (RdW == Rs2E)) ? 2'b01 :  // Forward from WB
                       2'b00;  // No forwarding

endmodule