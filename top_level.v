module superScalar (
    input  wire clk,
    input  wire rst
);
    // =========================================================
    // Parameters
    // =========================================================
    localparam int ROB_SIZE = 16;
    localparam int ROB_W    = $clog2(ROB_SIZE);
    localparam int OP_W     = 8;
    localparam int MAXLAT    = 4;

    // =========================================================
    // Wires (Internal Connections)
    // =========================================================
    // IF <-> Decode
    wire        if_stall;
    wire [31:0] if_pc, if_instr;
    wire        if_valid, id_valid;
    assign if_valid = ~rst;

    // Decode <-> ART/ARF
    wire [4:0]  rt_raddr0, rt_raddr1;
    wire        rt_rvalid0, rt_rvalid1;
    wire [ROB_W-1:0] rt_rtag0, rt_rtag1;
    wire        rt_wen;
    wire [4:0]  rt_waddr;
    wire [ROB_W-1:0] rt_wtag;
    wire [4:0]  arf_raddr0, arf_raddr1;
    wire [31:0] arf_rdata0, arf_rdata1;
    wire        arf_we;
    wire [4:0]  arf_waddr;
    wire [31:0] arf_wdata;

    // ROB / Commit
    wire        dec_rob_alloc_en, rob_full;
    wire [ROB_W-1:0] dec_rob_idx;
    wire        rob_commit_valid, rob_commit_store, rob_commit_dst_valid;
    wire [4:0]  rob_commit_areg;
    wire [31:0] rob_commit_value;
    wire        rob_commit_ready = 1'b1;

    // IQ Enqueue Wires (Int & Mem)
    wire intq_enq_valid, intq_enq_ready;
    wire [OP_W-1:0] intq_op; wire [31:0] intq_imm; wire [ROB_W-1:0] intq_dst_tag;
    // ... (سایر سیم‌های enqueue که در uDEC تعریف شده‌اند)

    // Execution Pipe Output Wires (New)
    wire x0_wb_valid; wire [ROB_W-1:0] x0_wb_tag; wire [31:0] x0_wb_value;
    wire l1_wb_valid; wire [ROB_W-1:0] l1_wb_tag; wire [31:0] l1_wb_value;
    wire s0_done;     wire [ROB_W-1:0] s0_tag;    wire [31:0] s0_addr, s0_data;

    // Global Write Back Broadcast Bus
    logic        wb_valid;
    logic [ROB_W-1:0] wb_tag;
    logic [31:0] wb_value;

    // =========================================================
    // Write Back Arbitration & Broadcast Logic
    // =========================================================
    // این بخش تعیین می‌کند کدام پایپ نتیجه‌اش را در ROB و IQ بنویسد
    always_comb begin
        if (x0_wb_valid) begin
            wb_valid = 1'b1;
            wb_tag   = x0_wb_tag;
            wb_value = x0_wb_value;
        end else if (l1_wb_valid) begin
            wb_valid = 1'b1;
            wb_tag   = l1_wb_tag;
            wb_value = l1_wb_value;
        end else begin
            wb_valid = 1'b0;
            wb_tag   = '0;
            wb_value = 32'b0;
        end
    end

    // =========================================================
    // 1. Frontend: IF & Decode
    // =========================================================
    IFstage uIF ( .clk(clk), .rst(rst), .in_pc(out_pc), .instruction1(if_instr) );

    IF2ID uIF2ID(
        .clk(clk), .rst(rst), .EN(~if_stall), .if_valid(if_valid),
        .flush(PCSrc), .PCplus4In(pc_if), .instructionIn(if_instr),
        .PCplus4OUt(pc_id), .instructionOut(id_instr), .id_valid(id_valid)
    );

    DecodeStage_IO2I_1W #(.TAG_W(ROB_W), .OP_W(OP_W)) uDEC (
        .clk(clk), .rst(rst), .if_valid(id_valid), .if_pc(pc_id), .if_instr(id_instr),
        .rob_has_free(~rob_full), .intq_enq_ready(intq_enq_ready), .memq_enq_ready(memq_enq_ready),
        .sb_wb_hazard(1'b0), .rob_alloc_en(dec_rob_alloc_en), .rob_alloc_tag(dec_rob_idx),
        // RT/ARF Interfaces
        .rt_raddr0(rt_raddr0), .rt_rvalid0(rt_rvalid0), .rt_rtag0(rt_rtag0),
        .rt_raddr1(rt_raddr1), .rt_rvalid1(rt_rvalid1), .rt_rtag1(rt_rtag1),
        .rt_wen(rt_wen), .rt_waddr(rt_waddr), .rt_wtag(rt_wtag),
        .arf_raddr0(arf_raddr0), .arf_rdata0(arf_rdata0),
        .arf_raddr1(arf_raddr1), .arf_rdata1(arf_rdata1),
        // Enqueue to IQs
        .intq_enq_valid(intq_enq_valid), .intq_op(intq_op), .intq_dst_tag(intq_dst_tag), // ...
        .memq_enq_valid(memq_enq_valid), .memq_op(memq_op), .memq_dst_tag(memq_dst_tag)  // ...
    );

    // =========================================================
    // 2. Out-of-Order Engine: IQs & Issue
    // =========================================================
    InstructionQueue #(.TAG_W(ROB_W)) uIQ_INT (
        .clk(clk), .rst(rst),
        .enq_valid(intq_enq_valid), .enq_ready(intq_enq_ready),
        .wb_valid(wb_valid), .wb_tag(wb_tag), .wb_value(wb_value), // Wakeup Connection
        .issue_ready(intq_issue_ready), .issue_valid(int_issue_valid) // ...
    );

    MemQueue_InOrder #(.TAG_W(ROB_W)) uMEMQ (
        .clk(clk), .rst(rst),
        .enq_valid(memq_enq_valid), .enq_ready(memq_enq_ready),
        .wb_valid(wb_valid), .wb_tag(wb_tag), .wb_value(wb_value), // Wakeup Connection
        .issue_ready(memq_issue_ready), .issue_valid(mem_issue_valid) // ...
    );

    IssueUnit_IO2I_3PIPE #(.TAG_W(ROB_W)) uISSUE (
        .intq_issue_valid(int_issue_valid), .intq_issue_ready(intq_issue_ready),
        .memq_issue_valid(mem_issue_valid), .memq_issue_ready(memq_issue_ready),
        .int_pipe_ready(1'b1), .load_pipe_ready(1'b1), .store_pipe_ready(1'b1),
        // To Pipes
        .int_pipe_valid(x0_valid), .int_pipe_op(x0_op), .int_pipe_dst_tag(x0_dst_tag),
        .load_pipe_valid(l0_valid), .load_pipe_dst_tag(l0_dst_tag),
        .store_pipe_valid(s0_valid), .store_pipe_tag(s0_dst_tag)
    );

    // =========================================================
    // 3. Execution Pipes
    // =========================================================
    Int_Pipe uINT_PIPE (
        .clk(clk), .rst(rst), .valid_in(x0_valid), .op(x0_op), 
        .tag_in(x0_dst_tag), .src0(x0_src0), .src1(x0_src1),
        .wb_valid(x0_wb_valid), .wb_tag(x0_wb_tag), .wb_value(x0_wb_value)
    );

    Load_Pipe uLD_PIPE (
        .clk(clk), .rst(rst), .valid_in(l0_valid), .base(l0_src0), .offset(l0_imm),
        .tag_in(l0_dst_tag), .mem_read_data(read_data), .mem_addr(mem_addr_bus),
        .wb_valid(l1_wb_valid), .wb_tag(l1_wb_tag), .wb_value(l1_wb_value)
    );

    Store_Pipe uST_PIPE (
        .clk(clk), .rst(rst), .valid_in(s0_valid), .base(s0_src0), .offset(s0_imm),
        .store_data(s0_src1), .tag_in(s0_dst_tag),
        .store_done(s0_done), .store_tag(s0_tag), .final_addr(s0_addr), .final_data(s0_data)
    );

    // =========================================================
    // 4. In-Order Commit: ROB & Files
    // =========================================================
    ROB #(.ROB_SIZE(ROB_SIZE), .ROB_W(ROB_W)) uROB (
        .clk(clk), .rst(rst),
        .dec_valid(dec_rob_alloc_en), .dec_rob_idx(dec_rob_idx),
        .wb_valid(wb_valid), .wb_rob_idx(wb_tag), .wb_value(wb_value), // WB Connection
        .commit_valid(rob_commit_valid), .commit_areg(rob_commit_areg),
        .commit_value(rob_commit_value), .commit_ready(rob_commit_ready)
    );

    ARF uARF (
        .clk(clk), .rst(rst), .we_c0(arf_we), .waddr_c0(arf_waddr), .wdata_c0(arf_wdata)
    );

    ART_2R1W #(.TAG_W(ROB_W)) uRT (
        .clk(clk), .rst(rst), .wen(rt_wen), .waddr(rt_waddr), .wtag(rt_wtag),
        .commit_en(arf_we), .commit_rd(arf_waddr), .commit_tag(wb_tag)
    );

    // =========================================================
    // 5. Memory & Storage
    // =========================================================
    data_memory memory (
        .clk(clk), .rst(rst), .mem_read(l0_valid), .mem_write(fsb_mem_wr),
        .adr(l0_valid ? mem_addr_bus : fsb_mem_addr), .write_data(fsb_mem_data),
        .read_data(read_data)
    );

    FSB uFSB (
        .clk(clk), .rst(rst), .store_done(s0_done), .store_addr(s0_addr), .store_data(s0_data),
        .commit_en(rob_commit_valid && rob_commit_store),
        .mem_wr(fsb_mem_wr), .mem_addr(fsb_mem_addr), .mem_data(fsb_mem_data)
    );

endmodule