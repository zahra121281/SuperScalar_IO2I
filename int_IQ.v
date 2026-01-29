module InstructionQueue #(
    parameter integer DEPTH   = 16,
    parameter integer OP_W    = 8,
    parameter integer IMM_W   = 32,
    parameter integer TAG_W   = 8,     // ROB tag width
    parameter integer DATA_W  = 32
)(
    input  wire                 clk,
    input  wire                 rst,

    // -------------------------
    // Enqueue 
    // -------------------------
    input  wire                 enq_valid,
    output wire                 enq_ready,   // 1 => has space

    input  wire [OP_W-1:0]      enq_op,
    input  wire [IMM_W-1:0]     enq_imm,

    // Dest: [S, V, DestTag]
    input  wire                 enq_spec,     // S
    input  wire                 enq_vdst,     // V (dest exists)
    input  wire [TAG_W-1:0]     enq_dst_tag,  // Dest field (ROB index/tag)

    // Src0: [V, P, SrcTag/SrcVal]
    input  wire                 enq_vsrc0,
    input  wire                 enq_psrc0,
    input  wire [TAG_W-1:0]     enq_src0_tag, // valid if P=1
    input  wire [DATA_W-1:0]    enq_src0_val, // valid if P=0

    // Src1: [V, P, SrcTag/SrcVal]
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
    // Issue (to Execute)
    // -------------------------
    input  wire                 issue_ready,  // execution unit can accept one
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
;
    // debug/optional
    output wire [$clog2(DEPTH+1)-1:0] count
);

    // -------------------------
    // Storage arrays (ordered by arrival)
    // -------------------------
    reg                      v     [0:DEPTH-1];

    reg [OP_W-1:0]           op    [0:DEPTH-1];
    reg [IMM_W-1:0]          imm   [0:DEPTH-1];

    reg                      spec  [0:DEPTH-1];
    reg                      vdst  [0:DEPTH-1];
    reg [TAG_W-1:0]          dst_tag [0:DEPTH-1];

    reg                      vsrc0 [0:DEPTH-1];
    reg                      psrc0 [0:DEPTH-1];
    reg [TAG_W-1:0]          src0_tag [0:DEPTH-1];
    reg [DATA_W-1:0]         src0_val [0:DEPTH-1];

    reg                      vsrc1 [0:DEPTH-1];
    reg                      psrc1 [0:DEPTH-1];
    reg [TAG_W-1:0]          src1_tag [0:DEPTH-1];
    reg [DATA_W-1:0]         src1_val [0:DEPTH-1];

    // number of valid entries (kept contiguous [0..n-1])
    reg [$clog2(DEPTH+1)-1:0] n;

    assign count = n;
    assign enq_ready = (n < DEPTH);

    // -------------------------
    // Ready logic per entry: sources must be either not-present or present & not-pending
    // -------------------------
    function automatic entry_ready;
        input integer idx;
        begin
            entry_ready =
                v[idx] &&
                ( (!vsrc0[idx]) || (vsrc0[idx] && !psrc0[idx]) ) &&
                ( (!vsrc1[idx]) || (vsrc1[idx] && !psrc1[idx]) );
        end
    endfunction

    // -------------------------
    // Select oldest ready entry (small DEPTH => simple scan)
    // -------------------------
    reg sel_found;
    reg [$clog2(DEPTH)-1:0] sel_idx;

    integer i;
    always @(*) begin
        sel_found = 1'b0;
        sel_idx   = {($clog2(DEPTH)){1'b0}};
        for (i = 0; i < DEPTH; i = i + 1) begin
            if (!sel_found && (i < n) && entry_ready(i)) begin
                sel_found = 1'b1;
                sel_idx   = i[$clog2(DEPTH)-1:0];
            end
        end
    end

    wire issue_fire = sel_found && issue_ready;

    // -------------------------
    // Issue outputs = selected entry
    // -------------------------
    assign issue_valid   = sel_found;

    assign issue_op      = op[sel_idx];
    assign issue_imm     = imm[sel_idx];
    assign issue_spec    = spec[sel_idx];

    assign issue_vdst    = vdst[sel_idx];
    assign issue_dst_tag = dst_tag[sel_idx];

    assign issue_vsrc0   = vsrc0[sel_idx];
    assign issue_src0_val= src0_val[sel_idx];

    assign issue_vsrc1   = vsrc1[sel_idx];
    assign issue_src1_val= src1_val[sel_idx];

    integer j;
    always @(posedge clk) begin
        if (rst) begin
            n <= 0;
            for (j = 0; j < DEPTH; j = j + 1) begin
                v[j] <= 1'b0;
                op[j] <= {OP_W{1'b0}};
                imm[j] <= {IMM_W{1'b0}};
                spec[j] <= 1'b0;
                vdst[j] <= 1'b0;
                dst_tag[j] <= {TAG_W{1'b0}};
                vsrc0[j] <= 1'b0; psrc0[j] <= 1'b0; src0_tag[j] <= {TAG_W{1'b0}}; src0_val[j] <= {DATA_W{1'b0}};
                vsrc1[j] <= 1'b0; psrc1[j] <= 1'b0; src1_tag[j] <= {TAG_W{1'b0}}; src1_val[j] <= {DATA_W{1'b0}};
            end
        end else begin
            // 1) Wakeup (broadcast)
            if (wb_valid) begin
                for (j = 0; j < DEPTH; j = j + 1) begin
                    if (j < n) begin
                        if (vsrc0[j] && psrc0[j] && (src0_tag[j] == wb_tag)) begin
                            psrc0[j] <= 1'b0;
                            src0_val[j] <= wb_value;
                        end
                        if (vsrc1[j] && psrc1[j] && (src1_tag[j] == wb_tag)) begin
                            psrc1[j] <= 1'b0;
                            src1_val[j] <= wb_value;
                        end
                    end
                end
            end

            // 2) Issue/remove selected entry (shift to keep array packed)
            if (issue_fire) begin
                // shift entries down from sel_idx+1 .. n-1
                for (j = 0; j < DEPTH-1; j = j + 1) begin
                    if (j >= sel_idx && j < (n-1)) begin
                        v[j]       <= v[j+1];
                        op[j]      <= op[j+1];
                        imm[j]     <= imm[j+1];
                        spec[j]    <= spec[j+1];
                        vdst[j]    <= vdst[j+1];
                        dst_tag[j] <= dst_tag[j+1];

                        vsrc0[j]   <= vsrc0[j+1];
                        psrc0[j]   <= psrc0[j+1];
                        src0_tag[j]<= src0_tag[j+1];
                        src0_val[j]<= src0_val[j+1];

                        vsrc1[j]   <= vsrc1[j+1];
                        psrc1[j]   <= psrc1[j+1];
                        src1_tag[j]<= src1_tag[j+1];
                        src1_val[j]<= src1_val[j+1];
                    end
                end
                // clear last
                v[n-1] <= 1'b0;
                n <= n - 1'b1;
            end

            // 3) Enqueue at tail (after possible issue)
            // Note: if both issue_fire and enq happen, tail index changes; easiest is compute current n after issue.
            if (enq_valid && enq_ready) begin
                // current tail index:
                // if issue_fire happened this cycle, n already decremented above in sequential logic,
                // but nonblocking assigns mean we need a safe method.
                // Simpler: disallow enq and issue in same cycle? (not good)
                // We'll handle it by using a temporary "tail" variable in combinational and gate enqueue below.
            end
        end
    end

    // ---- Enqueue + issue same cycle fix ----
    // برای اینکه همزمان issue و enqueue درست کار کند، باید tail را با توجه به issue_fire حساب کنیم.
    wire [$clog2(DEPTH+1)-1:0] n_after_issue = n - (issue_fire ? 1'b1 : 1'b0);
    wire do_enq = enq_valid && (n_after_issue < DEPTH);

    // یک always_ff جدا برای enqueue که tail درست را استفاده کند
    always @(posedge clk) begin
        if (!rst) begin
            if (do_enq) begin
                // tail = n_after_issue
                v[n_after_issue]       <= 1'b1;

                op[n_after_issue]      <= enq_op;
                imm[n_after_issue]     <= enq_imm;

                spec[n_after_issue]    <= enq_spec;
                vdst[n_after_issue]    <= enq_vdst;
                dst_tag[n_after_issue] <= enq_dst_tag;

                vsrc0[n_after_issue]   <= enq_vsrc0;
                psrc0[n_after_issue]   <= enq_psrc0;
                src0_tag[n_after_issue]<= enq_src0_tag;
                src0_val[n_after_issue]<= enq_src0_val;

                vsrc1[n_after_issue]   <= enq_vsrc1;
                psrc1[n_after_issue]   <= enq_psrc1;
                src1_tag[n_after_issue]<= enq_src1_tag;
                src1_val[n_after_issue]<= enq_src1_val;

                // update n: if issue also happened, net change 0, else +1
                n <= n_after_issue + 1'b1;
            end else begin
                // if no enqueue, but issue may have happened, n update already done above
                // (keep as is)
            end
        end
    end

    // enq_ready باید با n_after_issue سنجیده شود (تا enqueue+issue همزمان ممکن باشد)
    assign enq_ready = (n_after_issue < DEPTH);

endmodule
