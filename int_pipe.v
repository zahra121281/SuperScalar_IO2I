module int_pipe (
    input  wire        clk,
    input  wire        rst,
    input  wire        valid_in,
    input  wire [7:0]  op,        // Opcode/Func
    input  wire [31:0] imm,
    input  wire [3:0]  tag_in,    // ROB Tag
    input  wire [31:0] src0,
    input  wire [31:0] src1,
    
    output reg         wb_valid,
    output reg [3:0]   wb_tag,
    output reg [31:0]  wb_value
);
    wire [31:0] alu_result;
    // از ماژول ALU که خودتان داشتید استفاده می‌کنیم
    // نکته: باید در دیکودر مشخص کنید که ورودی دوم ALU مقدار Imm است یا src1
    // در اینجا برای سادگی فرض می‌کنیم ALU Op قبلاً تعیین شده
    alu main_alu (
        .data1(src0),
        .data2(src1), // یا Imm بسته به دستور
        .alu_op(op[3:0]), 
        .alu_result(alu_result),
        .zero_flag(),
        .overflow()
    );

    always @(posedge clk) begin
        if (rst) begin
            wb_valid <= 1'b0;
        end else begin
            wb_valid <= valid_in;
            wb_tag   <= tag_in;
            wb_value <= alu_result;
        end
    end
endmodule