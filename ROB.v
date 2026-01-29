module ROB #(
    parameter ROB_SIZE = 16,
    parameter ROB_W    = $clog2(ROB_SIZE)
)(
    input  logic clk,
    input  logic rst,

    // ================= DECODE  =================
    input  logic        dec_valid,
    input  logic        dec_spec,
    input  logic        dec_store,
    input  logic        dec_dst_valid,
    input  logic [4:0]  dec_areg,     // architectural destination

    output logic        rob_full,
    output logic [ROB_W-1:0] dec_rob_idx,

    // ================= WRITEBACK ================= 
    input  logic        wb_valid,
    input  logic [ROB_W-1:0] wb_rob_idx,
    input  logic [31:0] wb_value,

    // ================= COMMIT ================= 
    output logic        commit_valid,
    output logic        commit_store,
    output logic        commit_dst_valid,
    output logic [4:0]  commit_areg,
    output logic [31:0] commit_value,
    input  logic        commit_ready   // memory / RF ready
);
    rob_entry_t rob [ROB_SIZE];

    logic [ROB_W-1:0] head, tail;
    logic [ROB_W:0]   count;

    /* ================= STATUS ================= */
    assign rob_full = (count == ROB_SIZE);
    assign dec_rob_idx = tail;

    /* ================= RESET ================= */
    integer i;
    always @(posedge clk or posedge rst) begin
        if (rst) begin
            head  <= '0;
            tail  <= '0;
            count <= '0;
            for (i = 0; i < ROB_SIZE; i++)
                rob[i].state <= ROB_FREE;
        end
    end

    /* ================= decATE (DECODE) ================= */
    always @(posedge clk) begin
        if (!rst && dec_valid && !rob_full) begin
            rob[tail].state <= ROB_PENDING;
            rob[tail].S     <= dec_spec;
            rob[tail].ST    <= dec_store;
            rob[tail].V     <= dec_dst_valid;
            rob[tail].Areg  <= dec_areg;

            tail  <= tail + 1'b1;
            count <= count + 1'b1;
        end
    end

    /* ================= WRITEBACK ================= */
    always @(posedge clk) begin
        if (wb_valid) begin
            rob[wb_rob_idx].value <= wb_value;
            rob[wb_rob_idx].state <= ROB_FINISHED;
        end
    end

    /* ================= COMMIT ================= */
    assign commit_valid =
        (count != 0) &&
        (rob[head].state == ROB_FINISHED);

    assign commit_store     = rob[head].ST;
    assign commit_dst_valid = rob[head].V;
    assign commit_areg      = rob[head].Areg;
    assign commit_value     = rob[head].value;

    always @(posedge clk) begin
        if (!rst && commit_valid && commit_ready) begin
            rob[head].state <= ROB_FREE;
            head  <= head + 1'b1;
            count <= count - 1'b1;
        end
    end

endmodule
