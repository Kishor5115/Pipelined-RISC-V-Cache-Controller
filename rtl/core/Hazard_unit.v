`ifndef HAZARD_UNIT_V
`define HAZARD_UNIT_V
// Hazard Detection and Forwarding Unit
// Handles data hazards, control hazards, and dual cache stalls (I-Cache + D-Cache)

module Hazard_unit(
    input wire rst,
    input wire RegwriteM,
    input wire RegwriteW,
    input wire [4:0] RdM,
    input wire [4:0] RdW,
    input wire [4:0] Rs1E,
    input wire [4:0] Rs2E,
    input wire ICacheStall,
    input wire DCacheStall,
    input wire branch_E,
    input wire jump_E,
    input wire predict_taken_E,
    input wire branch_taken_E,
    input wire ResultSrcE_0,
    input wire [4:0] RdE,
    input wire [4:0] Rs1D,
    input wire [4:0] Rs2D,
    output wire [1:0] ForwardAE,
    output wire [1:0] ForwardBE,
    output wire StallF,
    output wire StallD,
    output wire StallE,
    output wire FlushD,
    output wire FlushE
);

    wire CacheStall = ICacheStall || DCacheStall;

    wire load_use_hazard;
    assign load_use_hazard = ResultSrcE_0 &&
                             ((Rs1D == RdE) || (Rs2D == RdE)) &&
                             (RdE != 5'b00000);

    wire branch_misprediction;
    assign branch_misprediction = (branch_E && (predict_taken_E != branch_taken_E)) ||
                                   (jump_E && !predict_taken_E);

    assign StallF = CacheStall || load_use_hazard;
    assign StallD = CacheStall || load_use_hazard;
    assign StallE = CacheStall;

    assign FlushD = branch_misprediction && !CacheStall;
    assign FlushE = (branch_misprediction || load_use_hazard) && !CacheStall;

    assign ForwardAE = (!rst) ? 2'b00 :
                       (RegwriteM && (RdM != 5'b00000) && (RdM == Rs1E)) ? 2'b10 :
                       (RegwriteW && (RdW != 5'b00000) && (RdW == Rs1E)) ? 2'b01 :
                       2'b00;

    assign ForwardBE = (!rst) ? 2'b00 :
                       (RegwriteM && (RdM != 5'b00000) && (RdM == Rs2E)) ? 2'b10 :
                       (RegwriteW && (RdW != 5'b00000) && (RdW == Rs2E)) ? 2'b01 :
                       2'b00;

endmodule
`endif
