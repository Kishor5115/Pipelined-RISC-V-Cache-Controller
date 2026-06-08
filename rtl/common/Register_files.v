`ifndef REGISTER_FILES_V
`define REGISTER_FILES_V

// Register File with Internal Forwarding
// Returns the written value when reading the same register being written

module Reg_file(
    input wire clk,
    input wire rst,
    input wire [4:0] A1,      // Read address 1
    input wire [4:0] A2,      // Read address 2  
    input wire [4:0] A3,      // Write address
    input wire [31:0] WD3,    // Write data
    input wire WE3,           // Write enable
    output wire [31:0] RD1,   // Read data 1
    output wire [31:0] RD2    // Read data 2
);

    // 32 registers, each 32 bits
    reg [31:0] Registers [0:31];
    
    integer i;

    // Write logic (synchronous, negedge reset)
    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            for (i = 0; i < 32; i = i + 1)
                Registers[i] <= 32'b0;
        end 
        else if (WE3 && A3 != 5'b00000) begin
            Registers[A3] <= WD3;
        end
    end

    // Read logic with internal forwarding (bypass)
    // If reading a register being written this cycle, return the new value
    assign RD1 = (!rst) ? 32'd0 :
                 (WE3 && (A1 == A3) && (A3 != 5'b0)) ? WD3 :  // Forward from write
                 Registers[A1];
    
    assign RD2 = (!rst) ? 32'd0 :
                 (WE3 && (A2 == A3) && (A3 != 5'b0)) ? WD3 :  // Forward from write
                 Registers[A2];

endmodule
`endif
