`timescale 1ns/1ns
module data_memory(
    input clk, rst, mem_read, mem_write,
    input [31:0] adr, write_data,
    output reg [31:0] read_data,
    output [31:0] out1, out2
);

    reg [31:0] mem_data [0:511];
    integer i, f;

    initial begin
        $readmemb("datamemory.txt", mem_data);
    end

    always @(posedge clk) begin
        if (mem_write) begin
            mem_data[adr >> 2] <= write_data;
            $display("[MEM WRITE] Time=%0t | Address=%0d (Index %0d) | Data=%0d", $time, adr, adr >> 2, write_data);
        end
    end

    always @(mem_read, adr) begin
        if (mem_read) begin
            read_data <= mem_data[adr >> 2];
            $display("[MEM READ] Time=%0t | Address=%0d | DataHex=%h", $time, adr, mem_data[adr >> 2]);
        end
        else 
            read_data <= 32'b0;
    end

    initial begin
        $writememb("datamemory.txt", mem_data);
    end

    initial begin
        f = $fopen("datamemory.txt", "w");
        for (i = 0; i < 512; i = i + 1) begin
            $fwrite(f, "%b\n", mem_data[i]);
        end
        $fclose(f);
    end

    assign out1 = mem_data[500];
    assign out2 = mem_data[501];
endmodule


module commit_stage (
    intpu clk,rst,

);
   

endmodule
