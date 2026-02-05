module Load_Pipe (
    input  wire        clk,
    input  wire        rst,
    input  wire        valid_in,
    input  wire [31:0] base,
    input  wire [31:0] offset,
    input  wire [3:0]  tag_in,
    
    // اتصال به Data Memory
    output wire [31:0] mem_addr,
    input  wire [31:0] mem_read_data,
    
    output reg         wb_valid,
    output reg [3:0]   wb_tag,
    output reg [31:0]  wb_value
);
    reg [3:0]  tag_stage1;
    reg        valid_stage1;
    wire [31:0] addr = base + offset;

    assign mem_addr = addr; // آدرس در مرحله اول محاسبه و به حافظه فرستاده می‌شود

    always @(posedge clk) begin
        if (rst) begin
            valid_stage1 <= 1'b0;
            wb_valid     <= 1'b0;
        end else begin
            // Stage L0 -> L1
            valid_stage1 <= valid_in;
            tag_stage1   <= tag_in;
            
            // Stage L1 -> WB
            wb_valid <= valid_stage1;
            wb_tag   <= tag_stage1;
            wb_value <= mem_read_data; // دیتای خوانده شده از حافظه
        end
    end
endmodule