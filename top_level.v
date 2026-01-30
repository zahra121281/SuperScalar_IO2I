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
    localparam int MAXLAT   = 4;          // X=1, L=2, Y=4 طب

    // =========================================================
    // IF <-> Decode wires
    // =========================================================
    wire        if_stall;
    wire [31:0] if_pc;
    wire [31:0] if_instr;
    wire        if_valid,id_valid;

    // فعلاً IF همیشه valid تولید می‌کند (بعداً وقتی flush/redirect آمد بهتر می‌شود)
    assign if_valid = ~rst;

    // =========================================================
    // Decode <-> ART(RT) wires
    // =========================================================
    wire [4:0]          rt_raddr0, rt_raddr1;
    wire                rt_rvalid0, rt_rvalid1;
    wire [ROB_W-1:0]    rt_rtag0, rt_rtag1;

    wire                rt_wen;
    wire [4:0]          rt_waddr;
    wire [ROB_W-1:0]    rt_wtag;

    // commit -> RT clear
    wire                rt_commit_en;
    wire [4:0]          rt_commit_rd;
    wire [ROB_W-1:0]    rt_commit_tag;

    // =========================================================
    // Decode <-> ARF wires
    // =========================================================
    wire [4:0]  arf_raddr0, arf_raddr1;
    wire [31:0] arf_rdata0, arf_rdata1;

    // commit -> ARF write
    wire        arf_we;
    wire [4:0]  arf_waddr;
    wire [31:0] arf_wdata;

    // =========================================================
    // Decode <-> ROB wires
    // =========================================================
    wire               dec_rob_alloc_en;       // from DecodeStage
    wire               rob_full;
    wire [ROB_W-1:0]   dec_rob_idx;            // ROB tag/index allocated

    // ROB needs meta from Decode for allocation
    // در ROB interface شما: dec_store/dec_dst_valid/dec_areg و dec_spec و dec_valid
    wire               rob_dec_valid;
    wire               rob_dec_spec;
    wire               rob_dec_store;
    wire               rob_dec_dst_valid;
    wire [4:0]         rob_dec_areg;

    // =========================================================
    // Scoreboard wires (فعلاً hazard را وارد Decode نمی‌کنیم)
    // =========================================================
    wire        sb_accept;
    wire [4:0]  sb_rd;
    wire [1:0]  sb_fu_id;
    wire [$clog2(MAXLAT+1)-1:0] sb_wb_lat;
    wire        sb_wb_hazard0, sb_wb_hazard1, sb_wb_hazard_pair;

    // =========================================================
    // IQ wires
    // =========================================================
    wire intq_enq_valid, memq_enq_valid;
    wire intq_enq_ready, memq_enq_ready;

    // Int IQ enqueue payload
    wire [OP_W-1:0]   intq_op;
    wire [31:0]       intq_imm;
    wire              intq_spec;
    wire              intq_vdst;
    wire [ROB_W-1:0]  intq_dst_tag;
    wire              intq_vsrc0;
    wire              intq_psrc0;
    wire [ROB_W-1:0]  intq_src0_tag;
    wire [31:0]       intq_src0_val;
    wire              intq_vsrc1;
    wire              intq_psrc1;
    wire [ROB_W-1:0]  intq_src1_tag;
    wire [31:0]       intq_src1_val;

    // MemQ enqueue payload
    wire [OP_W-1:0]   memq_op;
    wire [31:0]       memq_imm;
    wire              memq_spec;
    wire              memq_vdst;
    wire [ROB_W-1:0]  memq_dst_tag;
    wire              memq_vsrc0;
    wire              memq_psrc0;
    wire [ROB_W-1:0]  memq_src0_tag;
    wire [31:0]       memq_src0_val;
    wire              memq_vsrc1;
    wire              memq_psrc1;
    wire [ROB_W-1:0]  memq_src1_tag;
    wire [31:0]       memq_src1_val;

    // =========================================================
    // WB broadcast 
    // =========================================================
    wire               wb_valid;
    wire [ROB_W-1:0]   wb_tag;
    wire [31:0]        wb_value;

    assign wb_valid = 1'b0;
    assign wb_tag   = '0;
    assign wb_value = 32'b0;

    // =========================================================
    // ROB Commit wires
    // =========================================================
    wire        rob_commit_valid;
    wire        rob_commit_store;
    wire        rob_commit_dst_valid;
    wire [4:0]  rob_commit_areg;
    wire [31:0] rob_commit_value;
    wire        rob_commit_ready;
    wire [31:0] pc_if, in_pc, out_pc, out_adder2,branch_adder_id;

    wire [31:0] pc_id, id_instr;

    // ==========================================================
    // instr IQ
    // ==========================================================
    wire int_issue_valid;
    wire [OP_W-1:0] int_issue_op;
    wire [31:0] int_issue_imm;
    wire int_issue_spec;
    wire int_issue_vdst;
    wire [ROB_W-1:0] int_issue_dst_tag;
    wire int_issue_vsrc0;
    wire [31:0] int_issue_src0_val;
    wire int_issue_vsrc1;
    wire [31:0] int_issue_src1_val;

    // ==========================================================
    // mem IQ
    // ==========================================================
    wire mem_issue_valid;
    wire [OP_W-1:0] mem_issue_op;
    wire [31:0] mem_issue_imm;
    wire mem_issue_spec;
    wire mem_issue_vdst;
    wire [ROB_W-1:0] mem_issue_dst_tag;
    wire mem_issue_vsrc0;
    wire [31:0] mem_issue_src0_val;
    wire mem_issue_vsrc1;
    wire [31:0] mem_issue_src1_val;

    wire memq_issue_ready;
    // ===========================================================
    // Issue wires 
    // ===========================================================
    wire x0_valid, l0_valid, s0_valid;
    wire [OP_W-1:0] x0_op, l0_op, s0_op;
    wire [31:0] x0_imm, l0_imm, s0_imm;
    wire [ROB_W-1:0] x0_dst_tag, l0_dst_tag, s0_dst_tag;
    wire [31:0] x0_src0, x0_src1, l0_src0, l0_src1, s0_src0, s0_src1;

    // =========================================================
    // FSB 
    // =========================================================

    wire fsb_mem_wr;
    wire [31:0] fsb_mem_addr, fsb_mem_data;

    wire intq_issue_ready;

    // فعلاً commit همیشه آماده است (بعداً اگر memory busy شد شرطی کن)
    assign rob_commit_ready = 1'b1;

	// // Logic: If (beq & zero) OR (bne & !zero) => Branch Taken
	assign PCSrc = (Branch & zero_ID) | (not_equal_Branch & ~zero_ID);
	
	// // Jump Address Calculation
	assign jump_address = {pc_id[31:28], instruction_id[25:0], 2'b00};

	// // Next PC Logic: Priority: Jump > Branch > PC+4
	// // (Note: Using separate MUXes or nested ternary operator)
	assign in_pc = (Jmp == 2'b01 || Jmp == 2'b10) ? jump_address : // Simple Jump support
				   (PCSrc) ? branch_adder_id : 
				   out_adder2;

	// // ====================================================
	// // 4. PIPELINE STAGES
	// // ====================================================

	// // --- PC ---
	adder adder_of_pc(.data1(out_pc), .data2(32'd4), .sum(out_adder2));
	
	pc PC(
		.clk(clk),
		.rst(rst),
		.en(Stall_n), 
		.in(in_pc),
		.out(out_pc)
	);
	
	assign pc_if = out_adder2;

    // =========================================================
    // IF Stage
    // =========================================================
    IFstage uIF (
        .clk(clk),
        .rst(rst),
        // .stall(if_stall),
        .in_pc(out_pc),
        .instruction1(if_instr)
    );

    IF2ID IF2ID(
		.clk(clk),
		.rst(rst),
		.EN(Stall), 
        .if_valid(if_valid),          
		.flush(PCSrc | (Jmp != 0)), 
		.PCplus4In(pc_if),
		.instructionIn(if_instr),
		.PCplus4OUt(pc_id),
		.instructionOut(id_instr),
        .id_valid(id_valid)
	);
    // =========================================================
    // ARF
    // =========================================================
    ARF uARF (
        .clk(clk),
        .rst(rst),

        .raddr0_a(arf_raddr0),
        .raddr0_b(arf_raddr1),
        .rdata0_a(arf_rdata0),
        .rdata0_b(arf_rdata1),

        .we_c0   (arf_we),
        .waddr_c0(arf_waddr),
        .wdata_c0(arf_wdata)
    );

    // =========================================================
    // ART / RT (2R1W)
    // =========================================================
    ART_2R1W #(.NREG(32), .TAG_W(ROB_W)) uRT (
        .clk(clk),
        .rst(rst),

        .raddr0(rt_raddr0),
        .rvalid0(rt_rvalid0),
        .rtag0  (rt_rtag0),

        .raddr1(rt_raddr1),
        .rvalid1(rt_rvalid1),
        .rtag1  (rt_rtag1),

        .wen   (rt_wen),
        .waddr (rt_waddr),
        .wtag  (rt_wtag),

        .commit_en (rt_commit_en),
        .commit_rd (rt_commit_rd),
        .commit_tag(rt_commit_tag)
    );

    // =========================================================
    // Decode Stage (IO2I, 1-wide)
    // =========================================================
    DecodeStage_IO2I_1W #(
        .TAG_W (ROB_W),
        .OP_W  (OP_W),
        .MAXLAT(MAXLAT)
    ) uDEC (
        // input
        .clk(clk),
        .rst(rst),

        // input
        .if_valid(id_valid),
        .if_pc   (pc_id),
        .if_instr(id_instr),

        // input
        .rob_has_free(~rob_full),
        .intq_enq_ready(intq_enq_ready),
        .memq_enq_ready(memq_enq_ready),

        // فعلاً hazard از SB را وارد نمی‌کنیم (بعداً با predecode درست می‌کنیم)
        .sb_wb_hazard(1'b0),

        // output
        .rob_alloc_en(dec_rob_alloc_en),
        // input
        .rob_alloc_tag(dec_rob_idx),

        // output
        .rt_raddr0(rt_raddr0),
        // input
        .rt_rvalid0(rt_rvalid0),
        .rt_rtag0  (rt_rtag0),
        
        // output
        .rt_raddr1(rt_raddr1),
        // input
        .rt_rvalid1(rt_rvalid1),
        .rt_rtag1  (rt_rtag1),

        // output
        .rt_wen  (rt_wen),
        // input
        .rt_waddr(rt_waddr),
        .rt_wtag (rt_wtag),

        //output
        .arf_raddr0(arf_raddr0),
        // input
        .arf_rdata0(arf_rdata0),
        // output
        .arf_raddr1(arf_raddr1),
        // input
        .arf_rdata1(arf_rdata1),

        // output
        .sb_accept(sb_accept),
        .sb_rd    (sb_rd),
        .sb_fu_id (sb_fu_id),
        .sb_wb_lat(sb_wb_lat),

        // output to IF
        .stall_frontend(if_stall),

        // output
        .intq_enq_valid(intq_enq_valid),
        .intq_op       (intq_op),
        .intq_imm      (intq_imm),
        .intq_spec     (intq_spec),
        .intq_vdst     (intq_vdst),
        .intq_dst_tag  (intq_dst_tag),
        .intq_vsrc0    (intq_vsrc0),
        .intq_psrc0    (intq_psrc0),
        .intq_src0_tag (intq_src0_tag),
        .intq_src0_val (intq_src0_val),
        .intq_vsrc1    (intq_vsrc1),
        .intq_psrc1    (intq_psrc1),
        .intq_src1_tag (intq_src1_tag),
        .intq_src1_val (intq_src1_val),

        // output
        .memq_enq_valid(memq_enq_valid),
        .memq_op       (memq_op),
        .memq_imm      (memq_imm),
        .memq_spec     (memq_spec),
        .memq_vdst     (memq_vdst),
        .memq_dst_tag  (memq_dst_tag),
        .memq_vsrc0    (memq_vsrc0),
        .memq_psrc0    (memq_psrc0),
        .memq_src0_tag (memq_src0_tag),
        .memq_src0_val (memq_src0_val),
        .memq_vsrc1    (memq_vsrc1),
        .memq_psrc1    (memq_psrc1),
        .memq_src1_tag (memq_src1_tag),
        .memq_src1_val (memq_src1_val)
    );

    // =========================================================
    // ROB 
    // =========================================================
    assign rob_dec_valid     = dec_rob_alloc_en;
    assign rob_dec_spec      = 1'b0;
    assign rob_dec_store     = memq_enq_valid && (memq_vdst == 1'b0); // store: vdst=0
    assign rob_dec_dst_valid = (intq_enq_valid && intq_vdst) || (memq_enq_valid && memq_vdst);
    assign rob_dec_areg      = sb_rd;

    ROB #(.ROB_SIZE(ROB_SIZE), .ROB_W(ROB_W)) uROB (
        .clk(clk),
        .rst(rst),

        .dec_valid    (rob_dec_valid),
        .dec_spec     (rob_dec_spec),
        .dec_store    (rob_dec_store),
        .dec_dst_valid(rob_dec_dst_valid),
        .dec_areg     (rob_dec_areg),

        .rob_full     (rob_full),
        .dec_rob_idx  (dec_rob_idx),

        .wb_valid     (wb_valid),
        .wb_rob_idx   (wb_tag),
        .wb_value     (wb_value),

        .commit_valid    (rob_commit_valid),
        .commit_store    (rob_commit_store),
        .commit_dst_valid(rob_commit_dst_valid),
        .commit_areg     (rob_commit_areg),
        .commit_value    (rob_commit_value),
        .commit_ready    (rob_commit_ready)
    );

    // =========================================================
    // Commit -> ARF + RT + SB
    // =========================================================
    assign arf_we    = rob_commit_valid && rob_commit_ready && rob_commit_dst_valid && (rob_commit_areg != 5'd0);
    assign arf_waddr = rob_commit_areg;
    assign arf_wdata = rob_commit_value;

    assign rt_commit_en  = rob_commit_valid && rob_commit_ready && rob_commit_dst_valid && (rob_commit_areg != 5'd0);
    assign rt_commit_rd  = rob_commit_areg;
    // در ROB interface شما tag commit بیرون نیامده؛ اگر نیاز داری RT دقیق پاک شود،
    // باید ROB خروجی commit tag بدهد. فعلاً پاک‌سازی RT را می‌توانی ساده‌تر کنی (کل رجیستر را clear نکن!)
    // پیشنهاد: به ROB یک خروجی commit_rob_idx اضافه کن.
    assign rt_commit_tag = '0;   // TODO: add commit_rob_idx output from ROB

    // SB commit: وقتی ARF واقعاً نوشته شد
    // (SB commit_en فقط یک rd می‌خواهد)
    wire sb_commit_en = arf_we;
    wire [4:0] sb_commit_rd = rob_commit_areg;

    // =========================================================
    // INT IQ
    // =========================================================
    InstructionQueue #(
        .DEPTH(16),
        .OP_W(OP_W),
        .IMM_W(32),
        .TAG_W(ROB_W),
        .DATA_W(32)
    ) uIQ_INT (
        .clk(clk),
        .rst(rst),

        .enq_valid(intq_enq_valid),
        .enq_ready(intq_enq_ready),

        .enq_op(intq_op),
        .enq_imm(intq_imm),

        .enq_spec(intq_spec),
        .enq_vdst(intq_vdst),
        .enq_dst_tag(intq_dst_tag),

        .enq_vsrc0(intq_vsrc0),
        .enq_psrc0(intq_psrc0),
        .enq_src0_tag(intq_src0_tag),
        .enq_src0_val(intq_src0_val),

        .enq_vsrc1(intq_vsrc1),
        .enq_psrc1(intq_psrc1),
        .enq_src1_tag(intq_src1_tag),
        .enq_src1_val(intq_src1_val),

        .wb_valid(wb_valid),
        .wb_tag(wb_tag),
        .wb_value(wb_value),

        .issue_ready(intq_issue_ready),
        .issue_valid(int_issue_valid),
        .issue_op(int_issue_op),
        .issue_imm(int_issue_imm),
        .issue_spec(int_issue_spec),
        .issue_vdst(int_issue_vdst),
        .issue_dst_tag(int_issue_dst_tag),
        .issue_vsrc0(int_issue_vsrc0),
        .issue_src0_val(int_issue_src0_val),
        .issue_vsrc1(int_issue_vsrc1),
        .issue_src1_val(int_issue_src1_val),
        .count() ////////////////////////////////////////////////
    );

    // =========================================================
    // MemQueue (LD/ST In-order)
    // =========================================================
    MemQueue_InOrder #(
        .DEPTH(16),
        .OP_W(OP_W),
        .IMM_W(32),
        .TAG_W(ROB_W),
        .DATA_W(32)
    ) uMEMQ (
        .clk(clk),
        .rst(rst),

        .enq_valid(memq_enq_valid),
        .enq_ready(memq_enq_ready),

        .enq_op(memq_op),
        .enq_imm(memq_imm),

        .enq_spec(memq_spec),
        .enq_vdst(memq_vdst),
        .enq_dst_tag(memq_dst_tag),

        .enq_vsrc0(memq_vsrc0),
        .enq_psrc0(memq_psrc0),
        .enq_src0_tag(memq_src0_tag),
        .enq_src0_val(memq_src0_val),

        .enq_vsrc1(memq_vsrc1),
        .enq_psrc1(memq_psrc1),
        .enq_src1_tag(memq_src1_tag),
        .enq_src1_val(memq_src1_val),

        .wb_valid(wb_valid),
        .wb_tag(wb_tag),
        .wb_value(wb_value),

        .flush(1'b0),

      
        .issue_ready(memq_issue_ready),
        .issue_valid(mem_issue_valid),
        .issue_op(mem_issue_op),
        .issue_imm(mem_issue_imm),
        .issue_spec(mem_issue_spec),
        .issue_vdst(mem_issue_vdst),
        .issue_dst_tag(mem_issue_dst_tag),
        .issue_vsrc0(mem_issue_vsrc0),
        .issue_src0_val(mem_issue_src0_val),
        .issue_vsrc1(mem_issue_vsrc1),
        .issue_src1_val(mem_issue_src1_val),

        .count() ///////////////////////////////////////////////
    );

    IssueUnit_IO2I #(
        .OP_W(OP_W), .IMM_W(32), .TAG_W(ROB_W), .DATA_W(32)
        ) uISSUE (
        .clk(clk),
        .rst(rst),

        .int_issue_valid(int_issue_valid),
        .int_issue_op(int_issue_op),
        .int_issue_imm(int_issue_imm),
        .int_issue_spec(int_issue_spec),
        .int_issue_vdst(int_issue_vdst),
        .int_issue_dst_tag(int_issue_dst_tag),
        .int_issue_vsrc0(int_issue_vsrc0),
        .int_issue_src0_val(int_issue_src0_val),
        .int_issue_vsrc1(int_issue_vsrc1),
        .int_issue_src1_val(int_issue_src1_val),
        .intq_issue_ready(intq_issue_ready),

        .mem_issue_valid(mem_issue_valid),
        .mem_issue_op(mem_issue_op),
        .mem_issue_imm(mem_issue_imm),
        .mem_issue_spec(mem_issue_spec),
        .mem_issue_vdst(mem_issue_vdst),
        .mem_issue_dst_tag(mem_issue_dst_tag),
        .mem_issue_vsrc0(mem_issue_vsrc0),
        .mem_issue_src0_val(mem_issue_src0_val),
        .mem_issue_vsrc1(mem_issue_vsrc1),
        .mem_issue_src1_val(mem_issue_src1_val),
        .memq_issue_ready(memq_issue_ready),

        // until exec exists:
        .x0_ready(1'b1),
        .l0_ready(1'b1),
        .s0_ready(1'b1),

        .x0_valid(x0_valid),
        .x0_op(x0_op),
        .x0_imm(x0_imm),
        .x0_dst_tag(x0_dst_tag),
        .x0_src0(x0_src0),
        .x0_src1(x0_src1),

        .l0_valid(l0_valid),
        .l0_op(l0_op),
        .l0_imm(l0_imm),
        .l0_dst_tag(l0_dst_tag),
        .l0_src0(l0_src0),
        .l0_src1(l0_src1),

        .s0_valid(s0_valid),
        .s0_op(s0_op),
        .s0_imm(s0_imm),
        .s0_dst_tag(s0_dst_tag),
        .s0_src0(s0_src0),
        .s0_src1(s0_src1)
    );

        
    // =========================================================
    // Scoreboard
    // =========================================================

    Scoreboard #(.NREG(32), .MAXLAT(MAXLAT), .F_BITS(2)) uSB (
        .clk(clk),
        .rst(rst),

        .dec0_valid     (if_valid),
        .dec0_writes_rf ( (intq_vdst || memq_vdst) ),   // تقریبی
        .dec0_rd        (sb_rd),
        .dec0_wb_lat    (sb_wb_lat),
        .dec0_fu        (sb_fu_id),

        .dec1_valid     (1'b0),
        .dec1_writes_rf (1'b0),
        .dec1_rd        (5'd0),
        .dec1_wb_lat    ('0),
        .dec1_fu        ('0),

        .accept0        (sb_accept),
        .accept1        (1'b0),

        .commit_en      (sb_commit_en),
        .commit_rd      (sb_commit_rd),

        .wb_hazard0     (sb_wb_hazard0),
        .wb_hazard1     (sb_wb_hazard1),
        .wb_hazard_pair (sb_wb_hazard_pair)
    );

    // =========================================================
    // Write Back 
    // =========================================================


    // =========================================================
    // FSB 
    // =========================================================

    FSB uFSB (
        .clk(clk),
        .rst(rst),

        .store_done(1'b0),
        .store_addr(32'd0),
        .store_data(32'd0),

        .commit_en(rob_commit_valid && rob_commit_ready && rob_commit_store),

        .mem_wr(fsb_mem_wr),
        .mem_addr(fsb_mem_addr),
        .mem_data(fsb_mem_data)
    );

    // =========================================================
    // Commit 
    // =========================================================

    data_memory memory(
        .clk(clk), .rst(rst),
        mem_read, mem_write,
        input [31:0] adr, write_data,
        output reg [31:0] read_data,
        output [31:0] out1, out2
    );


endmodule




    // reg [31:0] pc_reg = 32'b0;

    // // PC update: +8 each cycle (2 instructions) unless stalled
    // always @(posedge clk) begin
    //     if (rst) begin
    //         pc_reg <= 32'd0;
    //     end else if (!if_stall) begin ////////////////////
    //         pc_reg <= pc_reg + 32'd4;
    //     end
    // end
    