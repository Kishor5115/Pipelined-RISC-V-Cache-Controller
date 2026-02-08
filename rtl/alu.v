module ALU(
    input [31:0] A, B,
    input [3:0] ALUControl,
    output reg [31:0] Result,
    output Zero
);
    wire signed [31:0] signed_a, signed_b;
    assign signed_a = A;
    assign signed_b = B;

    // Synthesizable Trailing Zero Count (TZCNT) using priority encoder
    wire [5:0] tzcnt_result;
    assign tzcnt_result = A[0]  ? 6'd0  : A[1]  ? 6'd1  : A[2]  ? 6'd2  : A[3]  ? 6'd3  :
                          A[4]  ? 6'd4  : A[5]  ? 6'd5  : A[6]  ? 6'd6  : A[7]  ? 6'd7  :
                          A[8]  ? 6'd8  : A[9]  ? 6'd9  : A[10] ? 6'd10 : A[11] ? 6'd11 :
                          A[12] ? 6'd12 : A[13] ? 6'd13 : A[14] ? 6'd14 : A[15] ? 6'd15 :
                          A[16] ? 6'd16 : A[17] ? 6'd17 : A[18] ? 6'd18 : A[19] ? 6'd19 :
                          A[20] ? 6'd20 : A[21] ? 6'd21 : A[22] ? 6'd22 : A[23] ? 6'd23 :
                          A[24] ? 6'd24 : A[25] ? 6'd25 : A[26] ? 6'd26 : A[27] ? 6'd27 :
                          A[28] ? 6'd28 : A[29] ? 6'd29 : A[30] ? 6'd30 : A[31] ? 6'd31 : 6'd32;

    always @(*) begin
        case(ALUControl)
            4'b0000: Result = A + B;                        // ADD
            4'b0001: Result = A - B;                        // SUB
            4'b0010: Result = A & B;                        // AND
            4'b0011: Result = A | B;                        // OR
            4'b0100: Result = A ^ B;                        // XOR
            4'b0101: Result = {31'b0, signed_a < signed_b}; // SLT
            4'b0111: Result = {31'b0, A < B};               // SLTU
            4'b1000: Result = A << B[4:0];                  // SLL
            4'b1001: Result = signed_a >>> B[4:0];          // SRA
            4'b1010: Result = A >> B[4:0];                  // SRL
            4'b1011: Result = B;                            // LUI (pass immediate)
            4'b1110: Result = {26'b0, tzcnt_result};        // TZCNT (synthesizable)
            default: Result = 32'b0;
        endcase
    end

    assign Zero = (Result == 32'b0);

endmodule