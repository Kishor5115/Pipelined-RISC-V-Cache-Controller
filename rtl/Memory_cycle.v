// Memory Cycle - Memory Access Stage
// Cache is the PRIMARY memory path (not a parallel monitor)
// Data flows: Processor → Cache → Main Memory

`include "Cache_Word.v"

module Memory_cycle(
    input wire clk,
    input wire clk_cc,
    input wire rst,
    input wire RegwriteM,
    input wire [1:0] ResultSrcM,
    input wire MemwriteM,
    input wire [4:0] RdM,
    input wire [31:0] ALUResultM,
    input wire [31:0] WriteDataM,
    input wire [31:0] pc_plus4M,
    
    output wire CacheWait,
    output wire RegwriteW,
    output wire [1:0] ResultSrcW,
    output wire [4:0] RdW,
    output wire [31:0] ALUResultW,
    output wire [31:0] ReadDataW,
    output wire [31:0] pc_plus4W,
    
    // Cache statistics outputs
    output wire cache_hit_L1,
    output wire cache_hit_L2
);

    // Signals
    wire [31:0] ReadDataM;
    wire cache_ready;
    wire mem_read = ResultSrcM[0];  // LW instruction
    
    // MEM/WB Pipeline registers
    reg RegwriteM_W;
    reg [1:0] ResultSrcM_W;
    reg [4:0] RdM_W;
    reg [31:0] ALUResultM_W, ReadDataM_W, pc_plus4M_W;

    // ============================================================
    // Cache is the PRIMARY memory path
    // Processor → Cache → (L1 → L2 → Main Memory)
    // ============================================================
    Cache_Word #(
        .ADDR_WIDTH(32),
        .DATA_WIDTH(32),
        .L1_SIZE(32),
        .L2_SIZE(128),
        .MEM_SIZE(1024)
    ) data_cache (
        .clk(clk),
        .rst(rst),
        .address(ALUResultM),
        .write_data(WriteDataM),
        .mem_read(mem_read),
        .mem_write(MemwriteM),
        .read_data(ReadDataM),
        .cache_ready(cache_ready),
        .hit_L1(cache_hit_L1),
        .hit_L2(cache_hit_L2)
    );
    
    // Pipeline stalls when cache is busy (miss in progress)
    assign CacheWait = ~cache_ready & (mem_read | MemwriteM);

    // MEM/WB Pipeline Register
    // Only updates when cache is ready
    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            RegwriteM_W <= 1'b0;
            ResultSrcM_W <= 2'b00;
            RdM_W <= 5'b00000;
            ALUResultM_W <= 32'h00000000;
            pc_plus4M_W <= 32'h00000000;
            ReadDataM_W <= 32'h00000000;
        end
        else if (!CacheWait) begin
            RegwriteM_W <= RegwriteM;
            ResultSrcM_W <= ResultSrcM;
            RdM_W <= RdM;
            ALUResultM_W <= ALUResultM;
            pc_plus4M_W <= pc_plus4M;
            ReadDataM_W <= ReadDataM;
        end
        // Hold values when stalled
    end

    // Output assignments
    assign RegwriteW = (!rst) ? 1'b0 : RegwriteM_W;
    assign ResultSrcW = (!rst) ? 2'b00 : ResultSrcM_W;
    assign RdW = (!rst) ? 5'b00000 : RdM_W;
    assign ALUResultW = (!rst) ? 32'h00000000 : ALUResultM_W;
    assign pc_plus4W = (!rst) ? 32'h00000000 : pc_plus4M_W;
    assign ReadDataW = (!rst) ? 32'h00000000 : ReadDataM_W;

endmodule