`timescale 1ns/1ns


// opcodes
`define RT    6'b000000
`define addi  6'b001000
`define slti  6'b001010
`define lw    6'b010111
`define sw    6'b101011
`define beq   6'b000100
`define j     6'b000010
`define jal   6'b000011
`define ori   6'b001101
`define xori  6'b001111
`define bne   6'b000101
`define andi  6'b000001
`define lui   6'b000111
`define sltiu 6'b001011

// RT funcs (subset you need)
`define FUNC_JR    6'b001000
`define FUNC_JALR  6'b001001
`define FUNC_MULT  6'b011000   // adjust if your encoding differs
`define FUNC_MULTU 6'b011001


module ARF(
  input  wire        clk, rst,
  input  wire  [4:0] raddr0_a, raddr0_b,
//   input  wire  [4:0] raddr1_a, raddr1_b,
  output wire [31:0] rdata0_a, rdata0_b,
//   output wire [31:0] rdata1_a, rdata1_b,

  input  wire        we_c0,
  input  wire  [4:0] waddr_c0,
  input  wire [31:0] wdata_c0
);
  reg [31:0] regs[0:31];
  assign rdata0_a = regs[raddr0_a];
  assign rdata0_b = regs[raddr0_b];
//   assign rdata1_a = regs[raddr1_a];
//   assign rdata1_b = regs[raddr1_b];

  always @(posedge clk) begin
    if (rst) begin /* init */ end
    else if (we_c0 && (waddr_c0!=0)) regs[waddr_c0] <= wdata_c0;
  end
endmodule



module DecodeControl_IO2I_1W #(
    parameter integer MAXLAT = 4
)(
    input  wire        id_valid,
    input  wire [5:0]  opcode,
    input  wire [5:0]  func,
    input  wire [4:0]  rd,       // decoded rd field
    // resource status
    input  wire        rob_has_free,
    input  wire        sb_wb_hazard,     // hazard for this instruction (at computed wb_lat)
    input  wire        intq_enq_ready,
    input  wire        memq_enq_ready,

    // -------- decoded “classic” controls (optional outputs for datapath)
    output reg         Regwrite,
    output reg         MemRead,
    output reg         MemWrite,
    output reg         Branch,
    output reg         J_is_imm,          // jump immediate (j/jal)
    output reg         JR_is_reg,         // jr/jalr

    // -------- IO2I derived controls
    output wire        to_memq,
    output wire        writes_rf,
    output reg  [1:0]  fu_id,             // 00=X, 01=L, 10=S, 11=Y
    output reg  [$clog2(MAXLAT+1)-1:0] wb_lat,

    // dispatch control
    output wire        stall_frontend,
    output wire        dispatch,

    // side-effect enables (gated by dispatch)
    output wire        rob_alloc_en,
    output wire        rt_write_en,
    output wire        sb_accept,
    output wire        enq_int_valid,
    output wire        enq_mem_valid
);

    // -----------------------------
    // 1) Classic control decode (based on your controller)
    // -----------------------------
    always @(*) begin
        // defaults
        Regwrite = 1'b0;
        MemRead  = 1'b0;
        MemWrite = 1'b0;
        Branch   = 1'b0;
        J_is_imm = 1'b0;
        JR_is_reg= 1'b0;

        case (opcode)
            `RT: begin
                case (func)
                    `FUNC_JR:   begin JR_is_reg = 1'b1; Regwrite = 1'b0; end
                    `FUNC_JALR: begin JR_is_reg = 1'b1; Regwrite = 1'b1; end
                    default:    begin Regwrite = 1'b1; end
                endcase
            end
            `lw:   begin Regwrite = 1'b1; MemRead  = 1'b1; end
            `sw:   begin Regwrite = 1'b0; MemWrite = 1'b1; end
            `beq:  begin Branch   = 1'b1; end
            `bne:  begin Branch   = 1'b1; end
            `j:    begin J_is_imm = 1'b1; end
            `jal:  begin J_is_imm = 1'b1; Regwrite = 1'b1; end
            default: begin
                // addi/ori/xori/andi/lui/slti/sltiu -> Regwrite
                case (opcode)
                    `addi,`ori,`xori,`andi,`lui,`slti,`sltiu: Regwrite = 1'b1;
                    default: Regwrite = 1'b0;
                endcase
            end
        endcase
    end

    // -----------------------------
    // 2) IO2I class + writes_rf
    // -----------------------------
    assign to_memq   = MemRead || MemWrite;     // lw/sw
    assign writes_rf = Regwrite;                // includes jal/jalr

    // -----------------------------
    // 3) FU + WB latency for Scoreboard
    // -----------------------------
    always @(*) begin
        // defaults
        fu_id  = 2'b00; // X
        wb_lat = 0;

        if (MemRead) begin
            fu_id  = 2'b01;      // L
            wb_lat = 2;          // L0->L1->W
        end else if (opcode == `RT && (func == `FUNC_MULT || func == `FUNC_MULTU)) begin
            fu_id  = 2'b11;      // Y
            wb_lat = 4;          // Y0..Y3->W
        end else if (writes_rf) begin
            fu_id  = 2'b00;      // X
            wb_lat = 1;          // X0->W
        end else begin
            // store/branch/jump: no RF writeback => SB not used
            fu_id  = 2'b00;
            wb_lat = 0;
        end
    end

    // -----------------------------
    // 4) Stall/Dispatch logic
    // -----------------------------
    wire need_rob = !rob_has_free;
    wire need_sb  = writes_rf && sb_wb_hazard;
    wire need_q   = to_memq ? !memq_enq_ready : !intq_enq_ready;

    assign stall_frontend = id_valid && (need_rob || need_sb || need_q);
    assign dispatch       = id_valid && !stall_frontend;

    // -----------------------------
    // 5) Side-effects (gated)
    // -----------------------------
    assign rob_alloc_en  = dispatch;                       // IO2I: all instr enter ROB
    assign rt_write_en   = dispatch && writes_rf && (rd!=0);
    assign sb_accept     = dispatch && writes_rf && (rd!=0);

    assign enq_int_valid = dispatch && !to_memq;
    assign enq_mem_valid = dispatch &&  to_memq;

endmodule


module DecodeStage_IO2I_1W #(
    parameter integer TAG_W  = 8,
    parameter integer OP_W   = 8,
    parameter integer MAXLAT = 4
)(
    input  wire        clk,
    input  wire        rst,

    // from IF
    input  wire        if_valid,
    input  wire [31:0] if_pc,
    input  wire [31:0] if_instr,

    // resource status
    input  wire        rob_has_free,
    input  wire        intq_enq_ready,
    input  wire        memq_enq_ready,
    input  wire        sb_wb_hazard,     // hazard computed by SB for (writes_rf, wb_lat)

    // ROB allocate interface
    output wire        rob_alloc_en,
    input  wire [TAG_W-1:0] rob_alloc_tag,  // tag produced by ROB when alloc_en=1

    // RT interface (2R1W)
    output wire [4:0]  rt_raddr0,
    input  wire        rt_rvalid0,
    input  wire [TAG_W-1:0] rt_rtag0,

    output wire [4:0]  rt_raddr1,
    input  wire        rt_rvalid1,
    input  wire [TAG_W-1:0] rt_rtag1,

    output wire        rt_wen,
    output wire [4:0]  rt_waddr,
    output wire [TAG_W-1:0] rt_wtag,

    // ARF reads (2R)
    output wire [4:0]  arf_raddr0,
    input  wire [31:0] arf_rdata0,
    output wire [4:0]  arf_raddr1,
    input  wire [31:0] arf_rdata1,

    // SB update
    output wire        sb_accept,
    output wire [4:0]  sb_rd,
    output wire [1:0]  sb_fu_id,     // 00=X, 01=L, 10=S, 11=Y
    output wire [$clog2(MAXLAT+1)-1:0] sb_wb_lat,

    // to IF
    output wire        stall_frontend,

    // enqueue to Int IQ (Modified IQ fields)
    output wire        intq_enq_valid,
    output wire [OP_W-1:0]   intq_op,
    output wire [31:0]       intq_imm,
    output wire              intq_spec,
    output wire              intq_vdst,
    output wire [TAG_W-1:0]  intq_dst_tag,
    output wire              intq_vsrc0,
    output wire              intq_psrc0,
    output wire [TAG_W-1:0]  intq_src0_tag,
    output wire [31:0]       intq_src0_val,
    output wire              intq_vsrc1,
    output wire              intq_psrc1,
    output wire [TAG_W-1:0]  intq_src1_tag,
    output wire [31:0]       intq_src1_val,

    // enqueue to MemQueue (same format)
    output wire        memq_enq_valid,
    output wire [OP_W-1:0]   memq_op,
    output wire [31:0]       memq_imm,
    output wire              memq_spec,
    output wire              memq_vdst,
    output wire [TAG_W-1:0]  memq_dst_tag,
    output wire              memq_vsrc0,
    output wire              memq_psrc0,
    output wire [TAG_W-1:0]  memq_src0_tag,
    output wire [31:0]       memq_src0_val,
    output wire              memq_vsrc1,
    output wire              memq_psrc1,
    output wire [TAG_W-1:0]  memq_src1_tag,
    output wire [31:0]       memq_src1_val
);

    // -----------------------------
    // Field extract (MIPS)
    // -----------------------------
    wire [5:0] opcode = if_instr[31:26];
    wire [4:0] rs     = if_instr[25:21];
    wire [4:0] rt     = if_instr[20:16];
    wire [4:0] rd_f   = if_instr[15:11];
    wire [5:0] func   = if_instr[5:0];
    wire [31:0] imm_sext = {{16{if_instr[15]}}, if_instr[15:0]};

    // PC+4 for 1-wide
    wire [31:0] pc_plus4 = if_pc + 32'd4;

    // -----------------------------
    // Classic decode to get Regwrite/MemRead/MemWrite etc + IO2I derived (fu_id, wb_lat, to_memq)
    // We reuse the IO2I controller you already have.
    // -----------------------------
    wire Regwrite, MemRead, MemWrite, Branch, J_is_imm, JR_is_reg;
    wire to_memq;
    wire writes_rf;
    wire [1:0] fu_id;
    wire [$clog2(MAXLAT+1)-1:0] wb_lat;
    wire dispatch;

    // dest selection (MIPS): rd normally, rt for I-type, $31 for jal, rd for jalr
    // We compute dest here for RT write gating.
    reg [4:0] dest_arch;
    always @(*) begin
        dest_arch = rd_f;
        if (opcode != 6'b000000) dest_arch = rt;         // I-type -> rt
        if (opcode == 6'b000011) dest_arch = 5'd31;      // jal -> $ra
        if (opcode == 6'b000000 && func == 6'b001001) dest_arch = rd_f; // jalr -> rd
    end

    DecodeControl_IO2I_1W #(.MAXLAT(MAXLAT)) CTRL (
        .id_valid(if_valid),
        .opcode(opcode),
        .func(func),
        .rd(dest_arch),

        .rob_has_free(rob_has_free),
        .sb_wb_hazard(sb_wb_hazard),
        .intq_enq_ready(intq_enq_ready),
        .memq_enq_ready(memq_enq_ready),

        .Regwrite(Regwrite),
        .MemRead(MemRead),
        .MemWrite(MemWrite),
        .Branch(Branch),
        .J_is_imm(J_is_imm),
        .JR_is_reg(JR_is_reg),

        .to_memq(to_memq),
        .writes_rf(writes_rf),
        .fu_id(fu_id),
        .wb_lat(wb_lat),

        .stall_frontend(stall_frontend),
        .dispatch(dispatch),

        .rob_alloc_en(rob_alloc_en),
        .rt_write_en(rt_wen),
        .sb_accept(sb_accept),
        .enq_int_valid(intq_enq_valid),
        .enq_mem_valid(memq_enq_valid)
    );

    // -----------------------------
    // Hook RT/ARF read addresses
    // -----------------------------
    assign rt_raddr0  = rs;
    assign rt_raddr1  = rt;
    assign arf_raddr0 = rs;
    assign arf_raddr1 = rt;

    // RT write (rename dest -> rob_tag)
    assign rt_waddr = dest_arch;
    assign rt_wtag  = rob_alloc_tag;

    // -----------------------------
    // SB update fields
    // -----------------------------
    assign sb_rd     = dest_arch;
    assign sb_fu_id  = fu_id;
    assign sb_wb_lat = wb_lat;

    // -----------------------------
    // Build Modified-IQ operands for src0/src1
    // Rule:
    //  - if RT says pending: P=1, SrcTag=RTtag
    //  - else: P=0, SrcVal=ARF value
    // Also V indicates whether that source exists for this instruction.
    // -----------------------------

    // Source usage (simplified for your ISA):
    // - Most R-type ALU: uses rs & rt
    // - I-type ALU: uses rs, immediate (so rt is not a register source)
    // - lw/sw: uses rs as base; sw uses rt as store-data source; lw does NOT use rt as source
    // - j/jal: no reg sources
    // - jr/jalr: uses rs as jump target (and jalr writes link)
    reg uses_rs, uses_rt;
    always @(*) begin
        uses_rs = 1'b0;
        uses_rt = 1'b0;

        if (opcode == 6'b000000) begin
            // R-type
            uses_rs = 1'b1;
            // jr/jalr: only rs
            if (func == 6'b001000 || func == 6'b001001) begin
                uses_rt = 1'b0;
            end else begin
                uses_rt = 1'b1;
            end
        end else begin
            // I-type
            case (opcode)
                `lw: begin uses_rs = 1'b1; uses_rt = 1'b0; end
                `sw: begin uses_rs = 1'b1; uses_rt = 1'b1; end // store data in rt
                `beq, `bne: begin uses_rs = 1'b1; uses_rt = 1'b1; end
                `j, `jal: begin uses_rs = 1'b0; uses_rt = 1'b0; end
                default: begin uses_rs = 1'b1; uses_rt = 1'b0; end // addi/ori/andi/...
            endcase
        end
    end

    // Special case: jal/jalr produce link = PC+4
    // We model it as src0 valid with immediate value PC+4 (ready), no src1.
    wire is_jal  = (opcode == `jal);
    wire is_jalr = (opcode == `RT) && (func == 6'b001001);

    // Common src0 from rs unless jal/jalr
    wire src0_V = is_jal || is_jalr ? 1'b1 : uses_rs;
    wire src1_V = is_jal || is_jalr ? 1'b0 : uses_rt;

    // src0 pending/value
    wire src0_P = (is_jal || is_jalr) ? 1'b0 : (src0_V && rt_rvalid0);
    wire [TAG_W-1:0] src0_T = rt_rtag0;
    wire [31:0] src0_Val = (is_jal || is_jalr) ? pc_plus4 : arf_rdata0;

    // src1 pending/value
    wire src1_P = (src1_V && rt_rvalid1);
    wire [TAG_W-1:0] src1_T = rt_rtag1;
    wire [31:0] src1_Val = arf_rdata1;

    // -----------------------------
    // Pack uop fields for both queues (same format)
    // -----------------------------
    wire [OP_W-1:0] uop_op  = {2'b00, opcode}; // example: keep opcode; you can refine mapping
    wire [31:0]     uop_imm = imm_sext;        // for jal/j, you may prefer target imm later

    wire uop_spec = 1'b0;  // until you add branch prediction/speculation tracking

    wire uop_vdst = writes_rf && (dest_arch != 5'd0);

    // Destination tag = ROB tag (producer writes to ROB)
    wire [TAG_W-1:0] uop_dst_tag = rob_alloc_tag;

    // Common src formatting
    wire uop_vsrc0 = src0_V;
    wire uop_psrc0 = src0_P;
    wire [TAG_W-1:0] uop_src0_tag = src0_T;
    wire [31:0] uop_src0_val = src0_Val;

    wire uop_vsrc1 = src1_V;
    wire uop_psrc1 = src1_P;
    wire [TAG_W-1:0] uop_src1_tag = src1_T;
    wire [31:0] uop_src1_val = src1_Val;

    // Drive IntQ signals
    assign intq_op       = uop_op;
    assign intq_imm      = uop_imm;
    assign intq_spec     = uop_spec;
    assign intq_vdst     = uop_vdst;
    assign intq_dst_tag  = uop_dst_tag;

    assign intq_vsrc0    = uop_vsrc0;
    assign intq_psrc0    = uop_psrc0;
    assign intq_src0_tag = uop_src0_tag;
    assign intq_src0_val = uop_src0_val;

    assign intq_vsrc1    = uop_vsrc1;
    assign intq_psrc1    = uop_psrc1;
    assign intq_src1_tag = uop_src1_tag;
    assign intq_src1_val = uop_src1_val;

    // Drive MemQ signals
    assign memq_op       = uop_op;
    assign memq_imm      = uop_imm;
    assign memq_spec     = uop_spec;
    assign memq_vdst     = uop_vdst;
    assign memq_dst_tag  = uop_dst_tag;

    assign memq_vsrc0    = uop_vsrc0;
    assign memq_psrc0    = uop_psrc0;
    assign memq_src0_tag = uop_src0_tag;
    assign memq_src0_val = uop_src0_val;

    assign memq_vsrc1    = uop_vsrc1;
    assign memq_psrc1    = uop_psrc1;
    assign memq_src1_tag = uop_src1_tag;
    assign memq_src1_val = uop_src1_val;

endmodule
