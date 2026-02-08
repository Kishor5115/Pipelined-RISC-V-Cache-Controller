// 32-bit Word-Addressable Cache with L1 and L2
// This cache sits between the processor and main memory
// - L1: Direct-mapped, 32 entries, 1-cycle access on hit
// - L2: 4-way set-associative, 128 entries, 3-cycle access on hit
// - Main Memory: 10-cycle access on L2 miss

module Cache_Word #(
    parameter ADDR_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter L1_SIZE = 32,           // 32 cache lines in L1
    parameter L1_INDEX_BITS = 5,      // log2(32) = 5
    parameter L2_SIZE = 128,          // 128 cache lines in L2
    parameter L2_INDEX_BITS = 7,      // log2(128) = 7
    parameter L2_WAYS = 4,            // 4-way set-associative
    parameter MEM_SIZE = 1024         // Main memory size in words
)(
    input wire clk,
    input wire rst,
    input wire [ADDR_WIDTH-1:0] address,
    input wire [DATA_WIDTH-1:0] write_data,
    input wire mem_read,              // Load instruction
    input wire mem_write,             // Store instruction
    
    output reg [DATA_WIDTH-1:0] read_data,
    output reg cache_ready,           // 1 = data ready, 0 = stalling
    output reg hit_L1,
    output reg hit_L2
);

    // Address breakdown (word-addressed)
    wire [L1_INDEX_BITS-1:0] l1_index = address[L1_INDEX_BITS+1:2];  // Skip 2 LSBs (byte offset)
    wire [ADDR_WIDTH-L1_INDEX_BITS-3:0] l1_tag = address[ADDR_WIDTH-1:L1_INDEX_BITS+2];
    
    wire [L2_INDEX_BITS-1:0] l2_index = address[L2_INDEX_BITS+1:2];
    wire [ADDR_WIDTH-L2_INDEX_BITS-3:0] l2_tag = address[ADDR_WIDTH-1:L2_INDEX_BITS+2];
    
    wire [9:0] mem_index = address[11:2];  // Word address for main memory

    // L1 Cache: Direct-mapped
    reg [DATA_WIDTH-1:0] l1_data [0:L1_SIZE-1];
    reg [ADDR_WIDTH-L1_INDEX_BITS-3:0] l1_tags [0:L1_SIZE-1];
    reg l1_valid [0:L1_SIZE-1];
    
    // L2 Cache: 4-way set associative (simplified - using way 0 only for now)
    reg [DATA_WIDTH-1:0] l2_data [0:L2_SIZE-1];
    reg [ADDR_WIDTH-L2_INDEX_BITS-3:0] l2_tags [0:L2_SIZE-1];
    reg l2_valid [0:L2_SIZE-1];
    
    // Main Memory
    reg [DATA_WIDTH-1:0] main_memory [0:MEM_SIZE-1];
    
    // State machine for cache access
    localparam IDLE = 3'd0;
    localparam L1_ACCESS = 3'd1;
    localparam L2_ACCESS = 3'd2;
    localparam MEM_ACCESS = 3'd3;
    localparam DONE = 3'd4;
    
    reg [2:0] state;
    reg [3:0] delay_counter;
    reg [DATA_WIDTH-1:0] fetched_data;
    reg pending_read;
    
    // Latencies
    localparam L1_LATENCY = 1;
    localparam L2_LATENCY = 3;
    localparam MEM_LATENCY = 10;
    
    // Initialize
    integer i;
    initial begin
        for (i = 0; i < L1_SIZE; i = i + 1) begin
            l1_valid[i] = 1'b0;
            l1_tags[i] = 0;
            l1_data[i] = 0;
        end
        for (i = 0; i < L2_SIZE; i = i + 1) begin
            l2_valid[i] = 1'b0;
            l2_tags[i] = 0;
            l2_data[i] = 0;
        end
        for (i = 0; i < MEM_SIZE; i = i + 1) begin
            main_memory[i] = i * 10;  // Initialize with test pattern
        end
        state = IDLE;
        cache_ready = 1'b1;
        hit_L1 = 1'b0;
        hit_L2 = 1'b0;
    end
    
    // Check for L1 hit
    wire l1_hit = l1_valid[l1_index] && (l1_tags[l1_index] == l1_tag);
    
    // Check for L2 hit  
    wire l2_hit = l2_valid[l2_index] && (l2_tags[l2_index] == l2_tag);
    
    // State machine
    always @(posedge clk or negedge rst) begin
        if (!rst) begin
            state <= IDLE;
            hit_L1 <= 1'b0;
            hit_L2 <= 1'b0;
            delay_counter <= 0;
            pending_read <= 1'b0;
        end
        else begin
            case (state)
                IDLE: begin
                    hit_L1 <= 1'b0;
                    hit_L2 <= 1'b0;
                    
                    if (mem_read) begin
                        pending_read <= 1'b1;
                        if (!l1_hit) begin
                            // L1 miss - go to L2
                            delay_counter <= 0;
                            state <= L2_ACCESS;
                        end
                    end
                    else if (mem_write) begin
                        // Write-through to L1 and memory
                        l1_data[l1_index] <= write_data;
                        l1_tags[l1_index] <= l1_tag;
                        l1_valid[l1_index] <= 1'b1;
                        main_memory[mem_index] <= write_data;
                    end
                end
                
                L2_ACCESS: begin
                    delay_counter <= delay_counter + 1;
                    if (delay_counter >= L2_LATENCY - 1) begin
                        if (l2_hit) begin
                            // L2 hit
                            hit_L2 <= 1'b1;
                            // Update L1
                            l1_data[l1_index] <= l2_data[l2_index];
                            l1_tags[l1_index] <= l1_tag;
                            l1_valid[l1_index] <= 1'b1;
                            state <= IDLE;
                        end
                        else begin
                            // L2 miss - go to main memory
                            delay_counter <= 0;
                            state <= MEM_ACCESS;
                        end
                    end
                end
                
                MEM_ACCESS: begin
                    delay_counter <= delay_counter + 1;
                    if (delay_counter >= MEM_LATENCY - 1) begin
                        // Update L1 and L2
                        l1_data[l1_index] <= main_memory[mem_index];
                        l1_tags[l1_index] <= l1_tag;
                        l1_valid[l1_index] <= 1'b1;
                        l2_data[l2_index] <= main_memory[mem_index];
                        l2_tags[l2_index] <= l2_tag;
                        l2_valid[l2_index] <= 1'b1;
                        state <= IDLE;
                    end
                end
                
                default: state <= IDLE;
            endcase
        end
    end

    // Output Logic (Combinational)
    always @(*) begin
        cache_ready = 1'b1;
        read_data = 32'b0;
        
        case (state)
            IDLE: begin
                if (mem_read) begin
                    if (l1_hit) begin
                        cache_ready = 1'b1;
                        read_data = l1_data[l1_index];
                    end else begin
                        cache_ready = 1'b0; // Stall on miss
                    end
                end
            end
            
            L2_ACCESS: begin
                cache_ready = 1'b0;
                if (delay_counter >= L2_LATENCY - 1 && l2_hit) begin
                     // Data becomes available at end of L2 access
                     // In next cycle state -> IDLE and read_data -> l1_data
                     // But for this cycle, we could forward logic?
                     // Simpler: Just wait for state->IDLE transition. 
                     // This means extra cycle stall but safe.
                end
            end
            
            MEM_ACCESS: begin
                cache_ready = 1'b0;
            end
            
            default: cache_ready = 1'b1;
        endcase
    end

endmodule
