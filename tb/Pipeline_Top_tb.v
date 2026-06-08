// =============================================================================
// Pipeline_Top_tb.v — Sequential Testbench: Cache vs No-Cache
// =============================================================================
// Runs Cache mode first, then No-Cache mode in sequence.
// Prints comparative performance summary at the end.
// =============================================================================

`timescale 1ns/1ps

module Pipeline_Top_tb();

    reg clk = 1;
    reg rst;

    // =========================================================================
    // Single DUT — parameter selected via `define
    // =========================================================================
     `ifdef TEST_NOCACHE
        localparam DUT_USE_CACHE = 0;
    `else
        localparam DUT_USE_CACHE = 1;
    `endif

    Pipeline_Top #(.USE_CACHE(DUT_USE_CACHE)) dut (
        .clk(clk),
        .rst(rst)
    );

    always #10 clk = ~clk;

    // =========================================================================
    // Configuration
    // =========================================================================
    localparam CLK_PERIOD_NS = 20;
    localparam DATA_BASE_WORD = 256;
    localparam DATA_COUNT = 32;
    localparam EXPECTED_SUM = 528;     // sum(1..32)
    localparam TIMEOUT = 50000;

    integer init_i;

    // =========================================================================
    // Memory init helpers (Main_Memory stores 4 words per line)
    // =========================================================================
    `ifndef TEST_NOCACHE
    task automatic write_main_mem_word;
        input integer word_addr;
        input [31:0] data;
        integer line_idx;
        integer word_idx;
        reg [127:0] line;
        begin
            line_idx = word_addr / 4;
            word_idx = word_addr % 4;
            line = dut.gen_cache.main_mem.mem[line_idx];
            line[word_idx*32 +: 32] = data;
            dut.gen_cache.main_mem.mem[line_idx] = line;
        end
    endtask
    `else
    task automatic write_imem_word;
        input integer word_addr;
        input [31:0] data;
        integer line_idx;
        integer word_idx;
        reg [127:0] line;
        begin
            line_idx = word_addr / 4;
            word_idx = word_addr % 4;
            line = dut.gen_nocache.i_mem.mem[line_idx];
            line[word_idx*32 +: 32] = data;
            dut.gen_nocache.i_mem.mem[line_idx] = line;
        end
    endtask

    task automatic write_dmem_word;
        input integer word_addr;
        input [31:0] data;
        integer line_idx;
        integer word_idx;
        reg [127:0] line;
        begin
            line_idx = word_addr / 4;
            word_idx = word_addr % 4;
            line = dut.gen_nocache.d_mem.mem[line_idx];
            line[word_idx*32 +: 32] = data;
            dut.gen_nocache.d_mem.mem[line_idx] = line;
        end
    endtask
    `endif

    // =========================================================================
    // Performance Counters
    // =========================================================================
    integer cycles = 0;
    integer stalls = 0;
    integer flushes_cnt = 0;
    integer done_cycles = 0;
    reg     done = 0;
    integer icache_misses = 0;
    integer dcache_misses = 0;
    reg     prev_ic_stall = 0;
    reg     prev_dc_stall = 0;

    // =========================================================================
    // VCD (optional)
    // =========================================================================
    `ifdef DUMP_VCD
    initial begin
        $dumpfile("sim/Pipeline.vcd");
        $dumpvars(0, Pipeline_Top_tb);
    end
    `endif

    // =========================================================================
    // Test Execution
    // =========================================================================
    initial begin
        $display("");
        $display("╔════════════════════════════════════════════════════════════╗");
        `ifdef TEST_NOCACHE
        $display("║  RISC-V 5-Stage Pipeline — Benchmark (No-Cache Mode)       ║");
        `else
        $display("║  RISC-V 5-Stage Pipeline — Benchmark (Cache Mode)          ║");
        `endif
        $display("║  Test Program: Array Sum  sum(1..32) = 528                 ║");
        $display("╚════════════════════════════════════════════════════════════╝");
        $display("");

        #1;

        if (DUT_USE_CACHE == 1) begin
            // Cache mode memory init
            write_main_mem_word(0,  32'h00000093);   // addi x1, x0, 0
            write_main_mem_word(1,  32'h00000113);   // addi x2, x0, 0
            write_main_mem_word(2,  32'h02000193);   // addi x3, x0, 32
            write_main_mem_word(3,  32'h40000213);   // addi x4, x0, 1024
            write_main_mem_word(4,  32'h00211293);   // slli x5, x2, 2
            write_main_mem_word(5,  32'h00520333);   // add  x6, x4, x5
            write_main_mem_word(6,  32'h00032383);   // lw   x7, 0(x6)
            write_main_mem_word(7,  32'h007080b3);   // add  x1, x1, x7
            write_main_mem_word(8,  32'h00110113);   // addi x2, x2, 1
            write_main_mem_word(9,  32'hfe3146e3);   // blt  x2, x3, -20
            write_main_mem_word(10, 32'h00000013);   // nop
            write_main_mem_word(11, 32'h00000013);   // nop

            for (init_i = 0; init_i < DATA_COUNT; init_i = init_i + 1)
                write_main_mem_word(DATA_BASE_WORD + init_i, init_i + 1);
        end
        else begin
            // No-cache mode memory init
            write_imem_word(0,  32'h00000093);
            write_imem_word(1,  32'h00000113);
            write_imem_word(2,  32'h02000193);
            write_imem_word(3,  32'h40000213);
            write_imem_word(4,  32'h00211293);
            write_imem_word(5,  32'h00520333);
            write_imem_word(6,  32'h00032383);
            write_imem_word(7,  32'h007080b3);
            write_imem_word(8,  32'h00110113);
            write_imem_word(9,  32'hfe3146e3);
            write_imem_word(10, 32'h00000013);
            write_imem_word(11, 32'h00000013);

            for (init_i = 0; init_i < DATA_COUNT; init_i = init_i + 1)
                write_dmem_word(DATA_BASE_WORD + init_i, init_i + 1);
        end

        rst = 1'b0;
        #100;
        rst = 1'b1;

        while (!done && cycles < TIMEOUT) begin
            @(posedge clk);
        end

        $display("");
        $display("╔═════════════════════════════════════════════════════════════╗");
        `ifdef TEST_NOCACHE
        $display("║  RESULTS — No-Cache Mode                                    ║");
        `else
        $display("║  RESULTS — Cache Mode                                       ║");
        `endif
        $display("╠═════════════════════════════════════════════════════════════╣");
        $display("║  x1 (sum)        = %-10d (Expected: %0d)               ║",
                 dut.Decode_cycle.Register_file.Registers[1], EXPECTED_SUM);
        $display("║  x2 (i)          = %-10d (Expected: %0d)                ║",
                 dut.Decode_cycle.Register_file.Registers[2], DATA_COUNT);
        $display("║  Total Cycles    = %-10d                               ║", done_cycles);
        $display("║  IPC             = %-10f                               ║",
                 (DATA_COUNT * 6.0 + 4) / done_cycles);
        $display("║  Exec Time       = %-10d ns                            ║",
                 done_cycles * CLK_PERIOD_NS);
        $display("║  Pipeline Stalls = %-10d                               ║", stalls);
        $display("║  Pipeline Flushes= %-10d                               ║", flushes_cnt);

        if (DUT_USE_CACHE == 1) begin
            $display("║  I-Cache Misses  = %-10d                               ║", icache_misses);
            $display("║  D-Cache Misses  = %-10d                               ║", dcache_misses);
        end

        $display("╠═════════════════════════════════════════════════════════════╣");
        if (dut.Decode_cycle.Register_file.Registers[1] == EXPECTED_SUM &&
            dut.Decode_cycle.Register_file.Registers[2] == DATA_COUNT)
            $display("║  >>> TEST PASSED <<<                                        ║");
        else
            $display("║  >>> TEST FAILED <<<                                        ║");
        $display("╚═════════════════════════════════════════════════════════════╝");
        $display("");

        $finish;
    end

    // =========================================================================
    // Performance Monitoring
    // =========================================================================
    always @(posedge clk) begin
        if (rst) begin
            cycles <= cycles + 1;

            if (dut.StallD)  stalls     <= stalls + 1;
            if (dut.FlushE) flushes_cnt <= flushes_cnt + 1;

            if (dut.icache_stall && !prev_ic_stall)
                icache_misses <= icache_misses + 1;
            if (dut.dcache_stall && !prev_dc_stall)
                dcache_misses <= dcache_misses + 1;

            prev_ic_stall <= dut.icache_stall;
            prev_dc_stall <= dut.dcache_stall;

            if (!done &&
                dut.Decode_cycle.Register_file.Registers[1] == EXPECTED_SUM &&
                dut.Decode_cycle.Register_file.Registers[2] == DATA_COUNT) begin
                done <= 1'b1;
                done_cycles <= cycles;
            end
        end
    end

endmodule