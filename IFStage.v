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

    // // control (later you will add stall/flush/redirect)
    // input  wire        stall,      // if 1, keep PC (no fetch advance)

    input wire [31:0] in_pc,      // PC of instr1
    // output wire [31:0] out_pc4,     // PC+4 of instr2
    output wire [31:0] instruction1,
    // output wire [31:0] instruction2
);

    // Instruction memory fetch (2 parallel reads)
    inst_memory InstMem(
        .rst(rst),
        .addr1(in_pc),
        // .addr2(out_pc4),
        .instruction1(instruction1),
        // .instruction2(instruction2)
    );

endmodule



`timescale 1ns/1ns

module IF2ID(
    input clk,
    input rst,
    input flush,     
    input EN,        
    input [31:0] PCplus4In,
    input [31:0] instructionIn,
    output reg [31:0] PCplus4OUt,
    output reg [31:0] instructionOut
    );

  always @ (posedge clk) begin
    if (rst) begin
        PCplus4OUt <= 0;
        instructionOut <= 0;
    end
    else if (!EN) begin 
        PCplus4OUt <= PCplus4OUt;
        instructionOut <= instructionOut;
    end
    else if (flush) begin 
        PCplus4OUt <= 0;
        instructionOut <= 0;
    end
    else begin 
        PCplus4OUt <= PCplus4In;
        instructionOut <= instructionIn;
    end
end

endmodule