module Store_Pipe (
    input  wire        clk,
    input  wire        rst,
    input  wire        valid_in,
    input  wire [31:0] base,
    input  wire [31:0] offset,
    input  wire [31:0] store_data,
    input  wire [3:0]  tag_in,
    
    output reg         store_done,  // به FSB و ROB
    output reg [3:0]   store_tag,
    output reg [31:0]  final_addr,
    output reg [31:0]  final_data
);
    always @(posedge clk) begin
        if (rst) begin
            store_done <= 1'b0;
        end else begin
            store_done <= valid_in;
            store_tag  <= tag_in;
            final_addr <= base + offset;
            final_data <= store_data;
        end
    end
endmodule