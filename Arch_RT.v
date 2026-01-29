module ART_2R1W #(
    parameter integer NREG  = 32,
    parameter integer TAG_W = 8
)(
    input  wire              clk,
    input  wire              rst,

    // 2 read ports (rs, rt)
    input  wire [4:0]        raddr0,
    output wire              rvalid0,
    output wire [TAG_W-1:0]  rtag0,

    input  wire [4:0]        raddr1,
    output wire              rvalid1,
    output wire [TAG_W-1:0]  rtag1,

    // 1 write port (dest)
    input  wire              wen,
    input  wire [4:0]        waddr,
    input  wire [TAG_W-1:0]  wtag,

    // commit clear (only clear if committing tag matches current mapping)
    input  wire              commit_en,
    input  wire [4:0]        commit_rd,
    input  wire [TAG_W-1:0]  commit_tag
);
    reg             valid [0:NREG-1];
    reg [TAG_W-1:0] tag   [0:NREG-1];
    integer i;

    assign rvalid0 = valid[raddr0];
    assign rtag0   = tag[raddr0];

    assign rvalid1 = valid[raddr1];
    assign rtag1   = tag[raddr1];

    always @(posedge clk) begin
        if (rst) begin
            for (i=0; i<NREG; i=i+1) begin
                valid[i] <= 1'b0;
                tag[i]   <= {TAG_W{1'b0}};
            end
        end else begin
            if (commit_en && (commit_rd != 5'd0)) begin
                if (valid[commit_rd] && (tag[commit_rd] == commit_tag)) begin
                    valid[commit_rd] <= 1'b0;
                end
            end

            if (wen && (waddr != 5'd0)) begin
                valid[waddr] <= 1'b1;
                tag[waddr]   <= wtag;
            end
        end
    end
endmodule
