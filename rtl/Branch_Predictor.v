// Branch Predictor Module - 2-bit Saturating Counter with Branch Target Buffer
// Implements dynamic branch prediction using a simple but effective scheme

module Branch_Predictor #(
    parameter BTB_SIZE = 64,          // Branch Target Buffer entries
    parameter BTB_INDEX_BITS = 6,     // log2(BTB_SIZE)
    parameter BHT_SIZE = 256,         // Branch History Table entries  
    parameter BHT_INDEX_BITS = 8      // log2(BHT_SIZE)
)(
    input wire clk,
    input wire rst,
    
    // Fetch stage interface (prediction)
    input wire [31:0] pc_F,           // Current PC in Fetch stage
    output wire predict_taken,        // Prediction: 1 = taken, 0 = not taken
    output wire [31:0] predict_target,// Predicted branch target
    output wire btb_hit,              // BTB hit signal
    
    // Execute stage interface (update)
    input wire branch_E,              // Branch instruction in Execute stage
    input wire jump_E,                // Jump instruction in Execute stage
    input wire branch_taken_E,        // Actual branch outcome
    input wire [31:0] pc_E,           // PC of branch instruction
    input wire [31:0] target_E        // Actual branch target
);

    // ============================================================
    // Branch History Table (BHT) - 2-bit Saturating Counters
    // States: 00 = Strongly Not Taken, 01 = Weakly Not Taken
    //         10 = Weakly Taken, 11 = Strongly Taken
    // ============================================================
    reg [1:0] bht [0:BHT_SIZE-1];
    
    // BHT indexing
    wire [BHT_INDEX_BITS-1:0] bht_index_F = pc_F[BHT_INDEX_BITS+1:2];
    wire [BHT_INDEX_BITS-1:0] bht_index_E = pc_E[BHT_INDEX_BITS+1:2];
    
    // Prediction logic - taken if counter >= 2 (MSB is 1)
    wire [1:0] bht_counter_F = bht[bht_index_F];
    assign predict_taken = bht_counter_F[1];
    
    // ============================================================
    // Branch Target Buffer (BTB) - Caches branch targets
    // ============================================================
    reg [31:0] btb_target [0:BTB_SIZE-1];
    reg [31-BTB_INDEX_BITS-2:0] btb_tag [0:BTB_SIZE-1];  // Tag for BTB entry
    reg btb_valid [0:BTB_SIZE-1];
    
    // BTB indexing
    wire [BTB_INDEX_BITS-1:0] btb_index_F = pc_F[BTB_INDEX_BITS+1:2];
    wire [BTB_INDEX_BITS-1:0] btb_index_E = pc_E[BTB_INDEX_BITS+1:2];
    wire [31-BTB_INDEX_BITS-2:0] btb_tag_F = pc_F[31:BTB_INDEX_BITS+2];
    wire [31-BTB_INDEX_BITS-2:0] btb_tag_E = pc_E[31:BTB_INDEX_BITS+2];
    
    // BTB hit detection
    assign btb_hit = btb_valid[btb_index_F] && (btb_tag[btb_index_F] == btb_tag_F);
    assign predict_target = btb_hit ? btb_target[btb_index_F] : (pc_F + 32'd4);
    
    // ============================================================
    // Initialization
    // ============================================================
    integer i;
    initial begin
        for (i = 0; i < BHT_SIZE; i = i + 1) begin
            bht[i] = 2'b01;  // Initialize to Weakly Not Taken
        end
        for (i = 0; i < BTB_SIZE; i = i + 1) begin
            btb_valid[i] = 1'b0;
            btb_target[i] = 32'b0;
            btb_tag[i] = {(31-BTB_INDEX_BITS-1){1'b0}};
        end
    end
    
    // ============================================================
    // Update Logic (on resolved branches)
    // ============================================================
    always @(posedge clk) begin
        if (!rst) begin
            // Reset all entries
            for (i = 0; i < BHT_SIZE; i = i + 1) begin
                bht[i] <= 2'b01;
            end
            for (i = 0; i < BTB_SIZE; i = i + 1) begin
                btb_valid[i] <= 1'b0;
            end
        end
        else if (branch_E || jump_E) begin
            // Update BHT with 2-bit saturating counter
            if (branch_taken_E) begin
                // Increment counter (saturate at 3)
                if (bht[bht_index_E] != 2'b11)
                    bht[bht_index_E] <= bht[bht_index_E] + 1'b1;
            end
            else begin
                // Decrement counter (saturate at 0)
                if (bht[bht_index_E] != 2'b00)
                    bht[bht_index_E] <= bht[bht_index_E] - 1'b1;
            end
            
            // Update BTB on taken branches/jumps
            if (branch_taken_E || jump_E) begin
                btb_valid[btb_index_E] <= 1'b1;
                btb_target[btb_index_E] <= target_E;
                btb_tag[btb_index_E] <= btb_tag_E;
            end
        end
    end

endmodule
