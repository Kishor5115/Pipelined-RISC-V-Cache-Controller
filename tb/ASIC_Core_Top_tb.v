// =============================================================================
// ASIC_Core_Top_tb.v — Testbench for the ASIC hard block
// =============================================================================
// Instantiates ASIC_Core_Top (core + cache, AXI4-Full master) and connects it
// to an EXTERNAL Main_Memory (AXI4-Full slave) over the full AXI4 bus, exactly
// as the hardened macro would be integrated in an SoC.
//
// Verifies:
//   - The CPU executes the array-sum program (sum(1..32) = 528)
//   - I-Cache / D-Cache misses generate real AXI4-Full burst transactions
//     (AWLEN/ARLEN = 0, AWSIZE/ARSIZE = 4, INCR, WLAST/RLAST = 1)
// =============================================================================

`timescale 1ns/1ps

module ASIC_Core_Top_tb();

    reg clk = 1;
    reg rst;

    // =========================================================================
    // AXI4-Full bus between ASIC_Core_Top (master) and Main_Memory (slave)
    // =========================================================================
    wire [3:0]   axi_awid;
    wire [31:0]  axi_awaddr;
    wire [7:0]   axi_awlen;
    wire [2:0]   axi_awsize;
    wire [1:0]   axi_awburst;
    wire         axi_awvalid, axi_awready;
    wire [127:0] axi_wdata;
    wire [15:0]  axi_wstrb;
    wire         axi_wlast;
    wire         axi_wvalid, axi_wready;
    wire [3:0]   axi_bid;
    wire [1:0]   axi_bresp;
    wire         axi_bvalid, axi_bready;
    wire [3:0]   axi_arid;
    wire [31:0]  axi_araddr;
    wire [7:0]   axi_arlen;
    wire [2:0]   axi_arsize;
    wire [1:0]   axi_arburst;
    wire         axi_arvalid, axi_arready;
    wire [3:0]   axi_rid;
    wire [127:0] axi_rdata;
    wire [1:0]   axi_rresp;
    wire         axi_rlast;
    wire         axi_rvalid, axi_rready;

    // =========================================================================
    // DUT — ASIC hard block (master)
    // =========================================================================
    ASIC_Core_Top dut (
        .clk(clk), .rst(rst),
        .M_AXI_AWID(axi_awid), .M_AXI_AWADDR(axi_awaddr),
        .M_AXI_AWLEN(axi_awlen), .M_AXI_AWSIZE(axi_awsize),
        .M_AXI_AWBURST(axi_awburst), .M_AXI_AWVALID(axi_awvalid),
        .M_AXI_AWREADY(axi_awready),
        .M_AXI_WDATA(axi_wdata), .M_AXI_WSTRB(axi_wstrb),
        .M_AXI_WLAST(axi_wlast), .M_AXI_WVALID(axi_wvalid),
        .M_AXI_WREADY(axi_wready),
        .M_AXI_BID(axi_bid), .M_AXI_BRESP(axi_bresp),
        .M_AXI_BVALID(axi_bvalid), .M_AXI_BREADY(axi_bready),
        .M_AXI_ARID(axi_arid), .M_AXI_ARADDR(axi_araddr),
        .M_AXI_ARLEN(axi_arlen), .M_AXI_ARSIZE(axi_arsize),
        .M_AXI_ARBURST(axi_arburst), .M_AXI_ARVALID(axi_arvalid),
        .M_AXI_ARREADY(axi_arready),
        .M_AXI_RID(axi_rid), .M_AXI_RDATA(axi_rdata),
        .M_AXI_RRESP(axi_rresp), .M_AXI_RLAST(axi_rlast),
        .M_AXI_RVALID(axi_rvalid), .M_AXI_RREADY(axi_rready)
    );

    // =========================================================================
    // External Main Memory (AXI4-Full slave)
    // =========================================================================
    Main_Memory #(
        .ADDR_WIDTH(32), .LINE_SIZE(4),
        .MEM_DEPTH(4096), .LATENCY(10)
    ) main_mem (
        .clk(clk), .rst_n(rst),
        .S_AXI_AWID(axi_awid), .S_AXI_AWADDR(axi_awaddr),
        .S_AXI_AWLEN(axi_awlen), .S_AXI_AWSIZE(axi_awsize),
        .S_AXI_AWBURST(axi_awburst), .S_AXI_AWVALID(axi_awvalid),
        .S_AXI_AWREADY(axi_awready),
        .S_AXI_WDATA(axi_wdata), .S_AXI_WSTRB(axi_wstrb),
        .S_AXI_WLAST(axi_wlast), .S_AXI_WVALID(axi_wvalid),
        .S_AXI_WREADY(axi_wready),
        .S_AXI_BID(axi_bid), .S_AXI_BRESP(axi_bresp),
        .S_AXI_BVALID(axi_bvalid), .S_AXI_BREADY(axi_bready),
        .S_AXI_ARID(axi_arid), .S_AXI_ARADDR(axi_araddr),
        .S_AXI_ARLEN(axi_arlen), .S_AXI_ARSIZE(axi_arsize),
        .S_AXI_ARBURST(axi_arburst), .S_AXI_ARVALID(axi_arvalid),
        .S_AXI_ARREADY(axi_arready),
        .S_AXI_RID(axi_rid), .S_AXI_RDATA(axi_rdata),
        .S_AXI_RRESP(axi_rresp), .S_AXI_RLAST(axi_rlast),
        .S_AXI_RVALID(axi_rvalid), .S_AXI_RREADY(axi_rready)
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
    // Memory init helper (Main_Memory stores 4 words per line)
    // =========================================================================
    task automatic write_main_mem_word;
        input integer word_addr;
        input [31:0] data;
        integer line_idx;
        integer word_idx;
        reg [127:0] line;
        begin
            line_idx = word_addr / 4;
            word_idx = word_addr % 4;
            line = main_mem.mem[line_idx];
            line[word_idx*32 +: 32] = data;
            main_mem.mem[line_idx] = line;
        end
    endtask

    // =========================================================================
    // Performance / protocol counters
    // =========================================================================
    integer cycles = 0;
    integer done_cycles = 0;
    reg     done = 0;
    integer axi_rd_txns = 0;     // completed AXI read bursts
    integer axi_wr_txns = 0;     // completed AXI write bursts
    integer axi_proto_errs = 0;  // single-beat burst protocol violations

    // =========================================================================
    // VCD (optional)
    // =========================================================================
    `ifdef DUMP_VCD
    initial begin
        $dumpfile("sim/ASIC_Core.vcd");
        $dumpvars(0, ASIC_Core_Top_tb);
    end
    `endif

    // =========================================================================
    // Test Execution
    // =========================================================================
    initial begin
        $display("");
        $display("╔════════════════════════════════════════════════════════════╗");
        $display("║  ASIC_Core_Top — Core+Cache hard block + external AXI4 mem  ║");
        $display("║  Test Program: Array Sum  sum(1..32) = 528                 ║");
        $display("╚════════════════════════════════════════════════════════════╝");
        $display("");

        #1;

        // Program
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

        rst = 1'b0;
        #100;
        rst = 1'b1;

        while (!done && cycles < TIMEOUT) begin
            @(posedge clk);
        end

        $display("");
        $display("╔═════════════════════════════════════════════════════════════╗");
        $display("║  RESULTS — ASIC_Core_Top (external AXI4-Full memory)        ║");
        $display("╠═════════════════════════════════════════════════════════════╣");
        $display("║  x1 (sum)         = %-10d (Expected: %0d)              ║",
                 dut.Decode_cycle.Register_file.Registers[1], EXPECTED_SUM);
        $display("║  x2 (i)           = %-10d (Expected: %0d)               ║",
                 dut.Decode_cycle.Register_file.Registers[2], DATA_COUNT);
        $display("║  Total Cycles     = %-10d                              ║", done_cycles);
        $display("║  Exec Time        = %-10d ns                           ║",
                 done_cycles * CLK_PERIOD_NS);
        $display("║  AXI Read Bursts  = %-10d                              ║", axi_rd_txns);
        $display("║  AXI Write Bursts = %-10d                              ║", axi_wr_txns);
        $display("║  AXI Proto Errors = %-10d                              ║", axi_proto_errs);
        $display("╠═════════════════════════════════════════════════════════════╣");
        if (dut.Decode_cycle.Register_file.Registers[1] == EXPECTED_SUM &&
            dut.Decode_cycle.Register_file.Registers[2] == DATA_COUNT &&
            axi_rd_txns > 0 && axi_proto_errs == 0)
            $display("║  >>> TEST PASSED <<<                                        ║");
        else
            $display("║  >>> TEST FAILED <<<                                        ║");
        $display("╚═════════════════════════════════════════════════════════════╝");
        $display("");

        $finish;
    end

    // =========================================================================
    // AXI4-Full protocol monitoring
    // =========================================================================
    always @(posedge clk) begin
        if (rst) begin
            cycles <= cycles + 1;

            // Count completed read address handshakes + check burst attributes
            if (axi_arvalid && axi_arready) begin
                axi_rd_txns <= axi_rd_txns + 1;
                if (axi_arlen != 8'd0 || axi_arsize != 3'd4 ||
                    axi_arburst != 2'b01)
                    axi_proto_errs <= axi_proto_errs + 1;
            end
            // Count completed write address handshakes + check burst attributes
            if (axi_awvalid && axi_awready) begin
                axi_wr_txns <= axi_wr_txns + 1;
                if (axi_awlen != 8'd0 || axi_awsize != 3'd4 ||
                    axi_awburst != 2'b01)
                    axi_proto_errs <= axi_proto_errs + 1;
            end
            // Single-beat data must always assert LAST
            if (axi_wvalid && axi_wready && !axi_wlast)
                axi_proto_errs <= axi_proto_errs + 1;
            if (axi_rvalid && axi_rready && !axi_rlast)
                axi_proto_errs <= axi_proto_errs + 1;

            if (!done &&
                dut.Decode_cycle.Register_file.Registers[1] == EXPECTED_SUM &&
                dut.Decode_cycle.Register_file.Registers[2] == DATA_COUNT) begin
                done <= 1'b1;
                done_cycles <= cycles;
            end
        end
    end

endmodule
