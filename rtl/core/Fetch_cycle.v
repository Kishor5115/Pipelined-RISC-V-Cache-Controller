`ifndef FETCH_CYCLE_V
`define FETCH_CYCLE_V
// =============================================================================
//? Fetch_cycle.v — Instruction Fetch Stage with I-Cache and Branch Prediction
// =============================================================================
// - Harvard Architecture: I-Cache replaces zero-latency Instruction_Memory
// - With branch prediction support
// - Outputs: PCD, InstrD, pc_plus4D, ICacheStall
// - I-Cache ↔ L2 Interface exposed to top level
// =============================================================================    


module Fetch_cycle(
    input wire clk,
    input wire rst,
    input wire PCSrcE,
    input wire [31:0] PC_TargetE,
    input wire StallF,
    input wire FlushD,
    input wire predict_taken,
    input wire [31:0] predict_target,

    output wire [31:0] PCD,
    output wire [31:0] InstrD,
    output wire [31:0] pc_plus4D,
    output wire ICacheStall,

    // ---- I-Cache ↔ L2 Interface (exposed to top level) ----
    output wire        ic_l2_req,
    output wire        ic_l2_we,
    output wire [31:0] ic_l2_addr,
    output wire [127:0] ic_l2_wdata,
    input  wire [127:0] ic_l2_rdata,
    input  wire        ic_l2_ready
);

    wire [31:0] PC_F, PCF, pc_plus4F, InstrF;
    wire [31:0] PC_next_predicted;
    wire icache_stall;

    reg [31:0] InstrF_D, PCF_D, pc_plus4F_D;

    PC_Adder pc_adderF (
        .a(PCF),
        .b(32'h00000004),
        .c(pc_plus4F)
    );

    assign PC_next_predicted = predict_taken ? predict_target : pc_plus4F;


    //==============================================================================
    //? PC Mux: Select between predicted next PC and branch target
    //==============================================================================
    mux PC_Mux (
        .a(PC_next_predicted),
        .b(PC_TargetE),
        .c(PC_F),
        .sel(PCSrcE)
    );

    //==============================================================================
    //? Program Counter Register
    //==============================================================================
    P_C program_counter (
        .clk(clk),
        .rst(rst),
        .PC(PCF),
        .PCNext(PC_F),
        .en(~StallF)
    );


    //==============================================================================
    //? I-Cache Instantiation (Read-Only, 4-word lines, 64 lines total)
    //==============================================================================
    L1_Cache #(
        .ADDR_WIDTH(32),
        .DATA_WIDTH(32),
        .LINE_SIZE(4),
`ifdef SYNTH_SMALL_CACHE
        .NUM_LINES(16),
`else
        .NUM_LINES(64),
`endif
        .READ_ONLY(1)
    ) i_cache (
        .clk(clk),
        .rst_n(rst),
        .cpu_addr(PCF),
        .cpu_wdata(32'b0),
        .cpu_we(1'b0),
        .cpu_req(rst),
        .cpu_rdata(InstrF),
        .cpu_stall(icache_stall),
        .l2_req(ic_l2_req),
        .l2_we(ic_l2_we),
        .l2_addr(ic_l2_addr),
        .l2_wdata(ic_l2_wdata),
        .l2_rdata(ic_l2_rdata),
        .l2_ready(ic_l2_ready)
    );

    assign ICacheStall = icache_stall;

    // =========================================================================
    //? Pipeline Register Logic for Fetch to Decode Stage
    // - Flush on branch misprediction or jump
    // - Stall on I-Cache stall
    // =========================================================================
    always @(posedge clk or negedge rst) 
    begin
        if (!rst) 
        begin
            InstrF_D <= 32'h00000013;
            PCF_D <= 32'h00000000;
            pc_plus4F_D <= 32'h00000000;
        end
        else if (FlushD) 
        begin
            InstrF_D <= 32'h00000013;
            PCF_D <= 32'h00000000;
            pc_plus4F_D <= 32'h00000000;
        end
        else if (!StallF) 
        begin
            InstrF_D <= InstrF;
            pc_plus4F_D <= pc_plus4F;
            PCF_D <= PCF;
        end
    end

    assign InstrD = (!rst) ? 32'h00000013 : InstrF_D;
    assign PCD = (!rst) ? 32'h00000000 : PCF_D;
    assign pc_plus4D = (!rst) ? 32'h00000000 : pc_plus4F_D;

endmodule
`endif
