`define IQ_SIZE = 8;
`define ROB_W   = 5;

typedef enum logic [1:0] {
    ROB_FREE,
    ROB_PENDING,
    ROB_FINISHED
} rob_state_t;

typedef struct packed {
    rob_state_t state;
    logic       S;        // speculative
    logic       ST;       // store
    logic       V;        // dest valid
    logic [4:0] Areg;     // architectural register
    logic [31:0] value;  // result value
} rob_entry_t;
