`timescale 1ns/1ns
`define OP_LW 6'b010111
`define OP_SW 6'b101011

module IssueUnit_IO2I_3PIPE #(
    parameter int OP_W   = 8,
    parameter int IMM_W  = 32,
    parameter int TAG_W  = 4,   // = ROB_W
    parameter int DATA_W = 32
)(
    // -------------------------
    // From INT IQ  (OOO issue inside)
    // -------------------------
    input  wire               intq_issue_valid,
    input  wire [OP_W-1:0]    intq_issue_op,
    input  wire [IMM_W-1:0]   intq_issue_imm,
    input  wire               intq_issue_spec,
    input  wire               intq_issue_vdst,
    input  wire [TAG_W-1:0]   intq_issue_dst_tag,
    input  wire               intq_issue_vsrc0,
    input  wire [DATA_W-1:0]  intq_issue_src0_val,
    input  wire               intq_issue_vsrc1,
    input  wire [DATA_W-1:0]  intq_issue_src1_val,
    output wire               intq_issue_ready,

    // -------------------------
    // From MEM Queue (FIFO head only)
    // -------------------------
    input  wire               memq_issue_valid,
    input  wire [OP_W-1:0]    memq_issue_op,
    input  wire [IMM_W-1:0]   memq_issue_imm,
    input  wire               memq_issue_spec,
    input  wire               memq_issue_vdst,       // 1 for load, 0 for store (as you built)
    input  wire [TAG_W-1:0]   memq_issue_dst_tag,
    input  wire               memq_issue_vsrc0,
    input  wire [DATA_W-1:0]  memq_issue_src0_val,   // base
    input  wire               memq_issue_vsrc1,
    input  wire [DATA_W-1:0]  memq_issue_src1_val,   // store data (for sw)
    output wire               memq_issue_ready,

    // -------------------------
    // Pipe readiness (from pipeline stage registers / FU busy flags)
    // -------------------------
    input  wire               int_pipe_ready,   // X0 can accept
    input  wire               load_pipe_ready,  // L0 can accept
    input  wire               store_pipe_ready, // S0 can accept

    // -------------------------
    // To INT pipe (X0)
    // -------------------------
    output wire               int_pipe_valid,
    output wire [OP_W-1:0]    int_pipe_op,
    output wire [IMM_W-1:0]   int_pipe_imm,
    output wire [TAG_W-1:0]   int_pipe_dst_tag,
    output wire [DATA_W-1:0]  int_pipe_src0,
    output wire [DATA_W-1:0]  int_pipe_src1,

    // -------------------------
    // To LOAD pipe (L0)
    // -------------------------
    output wire               load_pipe_valid,
    output wire [OP_W-1:0]    load_pipe_op,
    output wire [IMM_W-1:0]   load_pipe_imm,
    output wire [TAG_W-1:0]   load_pipe_dst_tag,
    output wire [DATA_W-1:0]  load_pipe_base,
    output wire [DATA_W-1:0]  load_pipe_unused,  // optional

    // -------------------------
    // To STORE pipe (S0)
    // -------------------------
    output wire               store_pipe_valid,
    output wire [OP_W-1:0]    store_pipe_op,
    output wire [IMM_W-1:0]   store_pipe_imm,
    output wire [TAG_W-1:0]   store_pipe_tag,     // often unused, but keep for tracking
    output wire [DATA_W-1:0]  store_pipe_base,
    output wire [DATA_W-1:0]  store_pipe_data
);

    // -------------------------
    // classify memory op (from memq head)
    // -------------------------
    wire [5:0] mem_op6 = memq_issue_op[5:0];
    wire mem_is_lw = (mem_op6 == `OP_LW);
    wire mem_is_sw = (mem_op6 == `OP_SW);

    // memq head can issue only if:
    //  - valid head
    //  - opcode recognized
    //  - target pipe ready
    wire can_issue_load  = memq_issue_valid && mem_is_lw && load_pipe_ready;
    wire can_issue_store = memq_issue_valid && mem_is_sw && store_pipe_ready;

    // Note: if head is neither lw nor sw, we block memq (safe behavior)
    wire memq_can_issue = can_issue_load || can_issue_store;

    // intq can issue if pipe can accept
    wire intq_can_issue = intq_issue_valid && int_pipe_ready;

    // -------------------------
    // Ready back to queues = dequeue only when we actually consume
    // -------------------------
    assign memq_issue_ready = memq_can_issue; // FIFO pop only when issued
    assign intq_issue_ready = intq_can_issue; // IQ pop only when issued

    // -------------------------
    // Drive int pipe
    // -------------------------
    assign int_pipe_valid   = intq_can_issue;
    assign int_pipe_op      = intq_issue_op;
    assign int_pipe_imm     = intq_issue_imm;
    assign int_pipe_dst_tag = intq_issue_dst_tag;
    assign int_pipe_src0    = intq_issue_src0_val;
    assign int_pipe_src1    = intq_issue_src1_val;

    // -------------------------
    // Drive load pipe (only on lw)
    // -------------------------
    assign load_pipe_valid   = can_issue_load;
    assign load_pipe_op      = memq_issue_op;
    assign load_pipe_imm     = memq_issue_imm;
    assign load_pipe_dst_tag = memq_issue_dst_tag;
    assign load_pipe_base    = memq_issue_src0_val;   // base register value
    assign load_pipe_unused  = memq_issue_src1_val;   // not used for lw normally

    // -------------------------
    // Drive store pipe (only on sw)
    // -------------------------
    assign store_pipe_valid = can_issue_store;
    assign store_pipe_op    = memq_issue_op;
    assign store_pipe_imm   = memq_issue_imm;
    assign store_pipe_tag   = memq_issue_dst_tag;     // usually don't-care for store
    assign store_pipe_base  = memq_issue_src0_val;    // base register
    assign store_pipe_data  = memq_issue_src1_val;    // store data

endmodule
