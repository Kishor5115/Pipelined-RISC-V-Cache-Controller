// Final Array Sum Test with Real Cache
`timescale 1ns/1ps
`include "Pipeline_Top.v"

module Pipeline_Top_tb();

    reg clk = 1;
    reg clk_cc = 1;
    reg rst;
    
    Pipeline_Top dut (
        .clk(clk),
        .clk_cc(clk_cc),
        .rst(rst)
    );
    
    always #10 clk = ~clk;
    always #3 clk_cc = ~clk_cc;
    
    // Performance counters
    integer cycles = 0;
    integer stalls = 0;
    integer flushes = 0;
    
    always @(posedge clk) begin
        if (rst) begin
            cycles = cycles + 1;
            if (dut.StallD) stalls = stalls + 1;
            if (dut.FlushE) flushes = flushes + 1;
        end
    end
    
    initial begin
        $display("============================================================");
        $display("   RISC-V Processor with 2-Level Cache");
        $display("   Test: Array Sum  for(i=0; i<5; i++) sum += array[i]");
        $display("   Array: {10, 20, 30, 40, 50}");
        $display("============================================================");
        
        // Initialize Cache Main Memory
        dut.Memory_cycle.data_cache.main_memory[0] = 32'd10;
        dut.Memory_cycle.data_cache.main_memory[1] = 32'd20;
        dut.Memory_cycle.data_cache.main_memory[2] = 32'd30;
        dut.Memory_cycle.data_cache.main_memory[3] = 32'd40;
        dut.Memory_cycle.data_cache.main_memory[4] = 32'd50;
        
        rst = 1'b0;
        #100;
        rst = 1'b1;
        
        // Wait for program completion
        // Cache misses add significant latency (10 cycles each)
        #25000;
        
        $display("");
        $display("============================================================");
        $display("   SIMULATION RESULTS");
        $display("============================================================");
        $display("Registers:");
        $display("  x1 (sum) : %0d  (Expected: 150)", dut.Decode_cycle.Register_file.Registers[1]);
        $display("  x2 (i)   : %0d  (Expected: 5)", dut.Decode_cycle.Register_file.Registers[2]);
        $display("  x7 (val) : %0d  (Expected: 50)", dut.Decode_cycle.Register_file.Registers[7]);
        $display("");
        $display("Performance:");
        $display("  Cycles   : %0d", cycles);
        $display("  Stalls   : %0d", stalls);
        $display("  Flushes  : %0d", flushes);
        
        if (dut.Decode_cycle.Register_file.Registers[1] == 150 &&
            dut.Decode_cycle.Register_file.Registers[2] == 5) begin
            $display("");
            $display(">>> TEST PASSED SUCCESSFULLY <<<");
        end else begin
            $display("");
            $display(">>> TEST FAILED <<<");
        end
        $display("============================================================");
        
        $finish;
    end

endmodule