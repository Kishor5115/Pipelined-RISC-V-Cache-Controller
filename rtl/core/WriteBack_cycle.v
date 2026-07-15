`ifndef WRITEBACK_CYCLE_V
`define WRITEBACK_CYCLE_V

module WriteBack_cycle(clk,rst,RegwriteW,ResultSrcW,ALUResultW,ReadDataW,RdW,pc_plus4W,ResultW);

input clk,rst,RegwriteW;
input [1:0] ResultSrcW ;
input [4:0] RdW ;
input [31:0] ALUResultW,ReadDataW,pc_plus4W ;
output [31:0] ResultW ;

//=============================================================================
//? Writeback Stage Logic
//=============================================================================
// - Selects the correct value to write back to the register file based on ResultSrcW
// - ResultSrcW[1:0] encoding:
//   00: ALU Result (R-type, I-type arithmetic)
//   01: Memory Read Data (LW)
//   10: PC + 4 (for JAL)
//   11: Reserved (could be used for CSR or other future extensions)
// - RegwriteW controls whether the write back occurs (only for instructions that write to a register)
//============================================================================= 
mux_4_1 mux_write
(
    .a(ALUResultW),
    .b(ReadDataW),
    .c(pc_plus4W),
    .d(32'h00000000),
    .sel(ResultSrcW),
    .y(ResultW)
);

endmodule
`endif
