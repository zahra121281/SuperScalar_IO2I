module FSB (
    input  logic        clk,
    input  logic        rst,
    // Write from Store Execute stage
    input  logic        store_done,
    input  logic [31:0] store_addr,
    input  logic [31:0] store_data,
    // Commit interface
    input  logic        commit_en,
    // Memory interface
    output logic        mem_wr,
    output logic [31:0] mem_addr,
    output logic [31:0] mem_data
);
    logic        V;
    logic [31:0] Adr;
    logic [31:0] Data;
    logic [5:0]  ROB;

    always_ff @(posedge clk or posedge rst) begin
        if (rst) begin
            V <= 1'b0;
        end
        else begin
            // Store execution completes
            if (store_done) begin
                V    <= 1'b1;
                Adr  <= store_addr;
                Data <= store_data;
            end

            // Commit store
            if (commit_en && V ) begin
                assign mem_wr   = 1'b1;  
                assign mem_addr = Adr;
                assign mem_data = Data;
                V <= 1'b0;
            end
        end
    end
endmodule
