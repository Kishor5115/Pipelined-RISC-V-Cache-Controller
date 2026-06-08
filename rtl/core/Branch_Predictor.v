`ifndef BRANCH_PREDICTOR_V
`define BRANCH_PREDICTOR_V
// Branch Predictor Module - 2-bit Saturating Counter with Branch Target Buffer

module Branch_Predictor #(
    parameter BTB_SIZE = 64,
    parameter BTB_INDEX_BITS = 6,
    parameter BHT_SIZE = 256,
    parameter BHT_INDEX_BITS = 8
)(
    input wire clk,
    input wire rst,
    input wire [31:0] pc_F,
    output wire predict_taken,
    output wire [31:0] predict_target,
    output wire btb_hit,
    input wire branch_E,
    input wire jump_E,
    input wire branch_taken_E,
    input wire [31:0] pc_E,
    input wire [31:0] target_E
);

    reg [1:0] bht [0:BHT_SIZE-1];
    wire [BHT_INDEX_BITS-1:0] bht_index_F = pc_F[BHT_INDEX_BITS+1:2];
    wire [BHT_INDEX_BITS-1:0] bht_index_E = pc_E[BHT_INDEX_BITS+1:2];
    wire [1:0] bht_counter_F = bht[bht_index_F];
    assign predict_taken = bht_counter_F[1];

    reg [31:0] btb_target [0:BTB_SIZE-1];
    reg [31-BTB_INDEX_BITS-2:0] btb_tag [0:BTB_SIZE-1];
    reg btb_valid [0:BTB_SIZE-1];

    wire [BTB_INDEX_BITS-1:0] btb_index_F = pc_F[BTB_INDEX_BITS+1:2];
    wire [BTB_INDEX_BITS-1:0] btb_index_E = pc_E[BTB_INDEX_BITS+1:2];
    wire [31-BTB_INDEX_BITS-2:0] btb_tag_F = pc_F[31:BTB_INDEX_BITS+2];
    wire [31-BTB_INDEX_BITS-2:0] btb_tag_E = pc_E[31:BTB_INDEX_BITS+2];

    assign btb_hit = btb_valid[btb_index_F] && (btb_tag[btb_index_F] == btb_tag_F);
    assign predict_target = btb_hit ? btb_target[btb_index_F] : (pc_F + 32'd4);

    integer i;

    always @(posedge clk) begin
        if (!rst) begin
            for (i = 0; i < BHT_SIZE; i = i + 1) bht[i] <= 2'b01;
            for (i = 0; i < BTB_SIZE; i = i + 1) begin
                btb_valid[i] <= 1'b0;
                btb_target[i] <= 32'b0;
                btb_tag[i] <= {(31-BTB_INDEX_BITS-1){1'b0}};
            end
        end
        else if (branch_E || jump_E) begin
            if (branch_taken_E) begin
                if (bht[bht_index_E] != 2'b11)
                    bht[bht_index_E] <= bht[bht_index_E] + 1'b1;
            end else begin
                if (bht[bht_index_E] != 2'b00)
                    bht[bht_index_E] <= bht[bht_index_E] - 1'b1;
            end
            if (branch_taken_E || jump_E) begin
                btb_valid[btb_index_E] <= 1'b1;
                btb_target[btb_index_E] <= target_E;
                btb_tag[btb_index_E] <= btb_tag_E;
            end
        end
    end

endmodule
`endif
