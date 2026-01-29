module MemQueue_InOrder #(
    parameter integer DEPTH   = 16,
    parameter integer OP_W    = 8,
    parameter integer IMM_W   = 32,
    parameter integer TAG_W   = 8,     // ROB tag width
    parameter integer DATA_W  = 32
)(
    input  wire                 clk,
    input  wire                 rst,

    // -------------------------
    // Enqueue (from Decode/Rename) : 1-wide
    // -------------------------
    input  wire                 enq_valid,
    output wire                 enq_ready,

    input  wire [OP_W-1:0]      enq_op,
    input  wire [IMM_W-1:0]     enq_imm,

    input  wire                 enq_spec,     // S bit
    input  wire                 enq_vdst,     // dest valid? (load=1, store=0)
    input  wire [TAG_W-1:0]     enq_dst_tag,  // ROB tag destination for loads

    input  wire                 enq_vsrc0,
    input  wire                 enq_psrc0,
    input  wire [TAG_W-1:0]     enq_src0_tag,
    input  wire [DATA_W-1:0]    enq_src0_val,

    input  wire                 enq_vsrc1,
    input  wire                 enq_psrc1,
    input  wire [TAG_W-1:0]     enq_src1_tag,
    input  wire [DATA_W-1:0]    enq_src1_val,

    // -------------------------
    // Wakeup/Broadcast (from WB)
    // -------------------------
    input  wire                 wb_valid,
    input  wire [TAG_W-1:0]     wb_tag,
    input  wire [DATA_W-1:0]    wb_value,

    // -------------------------
    // Flush for misspeculation (optional, recommended)
    // When flush asserted, drop speculative entries (S=1)
    // -------------------------
    input  wire                 flush,

    // -------------------------
    // Issue/Dequeue (to LS Execute)
    // STRICT FIFO: only head can issue
    // -------------------------
    input  wire                 issue_ready,
    output wire                 issue_valid,

    output wire [OP_W-1:0]      issue_op,
    output wire [IMM_W-1:0]     issue_imm,
    output wire                 issue_spec,
    output wire                 issue_vdst,
    output wire [TAG_W-1:0]     issue_dst_tag,
    output wire                 issue_vsrc0,
    output wire [DATA_W-1:0]    issue_src0_val,
    output wire                 issue_vsrc1,
    output wire [DATA_W-1:0]    issue_src1_val,

    output wire [$clog2(DEPTH+1)-1:0] count
);

    // --------------------------------
    // FIFO storage
    // --------------------------------
    reg                    v      [0:DEPTH-1];

    reg [OP_W-1:0]         op     [0:DEPTH-1];
    reg [IMM_W-1:0]        imm    [0:DEPTH-1];

    reg                    spec   [0:DEPTH-1];
    reg                    vdst   [0:DEPTH-1];
    reg [TAG_W-1:0]        dst_tag[0:DEPTH-1];

    reg                    vsrc0  [0:DEPTH-1];
    reg                    psrc0  [0:DEPTH-1];
    reg [TAG_W-1:0]        src0_tag[0:DEPTH-1];
    reg [DATA_W-1:0]       src0_val[0:DEPTH-1];

    reg                    vsrc1  [0:DEPTH-1];
    reg                    psrc1  [0:DEPTH-1];
    reg [TAG_W-1:0]        src1_tag[0:DEPTH-1];
    reg [DATA_W-1:0]       src1_val[0:DEPTH-1];

    reg [$clog2(DEPTH)-1:0] head, tail;
    reg [$clog2(DEPTH+1)-1:0] n;

    assign count = n;

    wire full  = (n == DEPTH);
    wire empty = (n == 0);

    assign enq_ready = !full;

    // --------------------------------
    // Head readiness (STRICT IN-ORDER)
    // head is ready if:
    // - entry valid
    // - src0 either absent OR present and not pending
    // - src1 either absent OR present and not pending
    // --------------------------------
    wire head_ready =
        (!empty) && v[head] &&
        ( (!vsrc0[head]) || (vsrc0[head] && !psrc0[head]) ) &&
        ( (!vsrc1[head]) || (vsrc1[head] && !psrc1[head]) );

    wire deq_fire = head_ready && issue_ready;

    // --------------------------------
    // Issue outputs = head entry
    // --------------------------------
    assign issue_valid    = head_ready;

    assign issue_op       = op[head];
    assign issue_imm      = imm[head];
    assign issue_spec     = spec[head];
    assign issue_vdst     = vdst[head];
    assign issue_dst_tag  = dst_tag[head];

    assign issue_vsrc0    = vsrc0[head];
    assign issue_src0_val = src0_val[head];

    assign issue_vsrc1    = vsrc1[head];
    assign issue_src1_val = src1_val[head];

    integer i;

    always @(posedge clk) begin
        if (rst) begin
            head <= 0; tail <= 0; n <= 0;
            for (i=0; i<DEPTH; i=i+1) begin
                v[i] <= 1'b0;
                op[i] <= {OP_W{1'b0}};
                imm[i] <= {IMM_W{1'b0}};
                spec[i] <= 1'b0;
                vdst[i] <= 1'b0;
                dst_tag[i] <= {TAG_W{1'b0}};
                vsrc0[i] <= 1'b0; psrc0[i] <= 1'b0; src0_tag[i] <= {TAG_W{1'b0}}; src0_val[i] <= {DATA_W{1'b0}};
                vsrc1[i] <= 1'b0; psrc1[i] <= 1'b0; src1_tag[i] <= {TAG_W{1'b0}}; src1_val[i] <= {DATA_W{1'b0}};
            end
        end else begin
            // 1) Wakeup: update pending sources for ALL valid entries
            if (wb_valid) begin
                for (i=0; i<DEPTH; i=i+1) begin
                    if (v[i]) begin
                        if (vsrc0[i] && psrc0[i] && (src0_tag[i] == wb_tag)) begin
                            psrc0[i] <= 1'b0;
                            src0_val[i] <= wb_value;
                        end
                        if (vsrc1[i] && psrc1[i] && (src1_tag[i] == wb_tag)) begin
                            psrc1[i] <= 1'b0;
                            src1_val[i] <= wb_value;
                        end
                    end
                end
            end

            // 2) Flush: drop speculative entries (simple conservative version)
            // easiest implementation: rebuild FIFO by clearing all S=1.
            // (برای DEPTH کوچک قابل قبول است)
            if (flush) begin
                for (i=0; i<DEPTH; i=i+1) begin
                    if (v[i] && spec[i]) begin
                        v[i] <= 1'b0;
                    end
                end
                // NOTE: head/tail/n repair is complex; simplest is full reset on flush:
                // اگر می‌خواهی دقیق باشد، یا باید compact کنی یا کل صف را پاک کنی.
                // اینجا سیاست ساده‌تر: کل صف پاک.
                head <= 0; tail <= 0; n <= 0;
            end else begin
                // 3) Dequeue (issue) : STRICT FIFO
                if (deq_fire) begin
                    v[head] <= 1'b0;
                    head <= (head == DEPTH-1) ? 0 : head + 1'b1;
                    n <= n - 1'b1;
                end

                // 4) Enqueue
                if (enq_valid && enq_ready) begin
                    v[tail] <= 1'b1;

                    op[tail] <= enq_op;
                    imm[tail] <= enq_imm;

                    spec[tail] <= enq_spec;
                    vdst[tail] <= enq_vdst;
                    dst_tag[tail] <= enq_dst_tag;

                    vsrc0[tail] <= enq_vsrc0;
                    psrc0[tail] <= enq_psrc0;
                    src0_tag[tail] <= enq_src0_tag;
                    src0_val[tail] <= enq_src0_val;

                    vsrc1[tail] <= enq_vsrc1;
                    psrc1[tail] <= enq_psrc1;
                    src1_tag[tail] <= enq_src1_tag;
                    src1_val[tail] <= enq_src1_val;

                    tail <= (tail == DEPTH-1) ? 0 : tail + 1'b1;
                    n <= n + 1'b1;
                end
            end
        end
    end

endmodule
