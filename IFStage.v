`timescale 1ns/1ns

// =======================
// 2-wide Instruction Memory
// =======================
module inst_memory(
    input  wire        rst,
    input  wire [31:0] addr1,
    // input  wire [31:0] addr2,
    output wire [31:0] instruction1,
    // output wire [31:0] instruction2
);
    reg [31:0] mem_inst [0:255];

    initial begin
        $readmemb("instructionmemory.txt", mem_inst);
    end

    // word aligned access (addr >> 2)
    assign instruction1 = mem_inst[addr1[31:2]];
    // assign instruction2 = mem_inst[addr2[31:2]];

endmodule


// =======================
// IF Stage (Fetch 2 instructions/cycle)
// =======================
module IFstage (
    input  wire        clk,
    input  wire        rst,

    // control (later you will add stall/flush/redirect)
    input  wire        stall,      // if 1, keep PC (no fetch advance)

    output wire [31:0] out_pc,      // PC of instr1
    // output wire [31:0] out_pc4,     // PC+4 of instr2
    output wire [31:0] instruction1,
    // output wire [31:0] instruction2
);

    reg [31:0] pc_reg;

    // Current fetch addresses
    assign out_pc  = pc_reg;
   // assign out_pc4 = pc_reg + 32'd4;

    // Instruction memory fetch (2 parallel reads)
    inst_memory InstMem(
        .rst(rst),
        .addr1(out_pc),
        // .addr2(out_pc4),
        .instruction1(instruction1),
        // .instruction2(instruction2)
    );

    // PC update: +8 each cycle (2 instructions) unless stalled
    always @(posedge clk) begin
        if (rst) begin
            pc_reg <= 32'd0;
        end else if (!stall) begin
            pc_reg <= pc_reg + 32'd4;
        end
    end

endmodule
