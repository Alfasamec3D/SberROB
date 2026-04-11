`timescale 1ns / 1ps

module rob #(
    parameter INFO_WIDTH = 32,
    parameter DATA_WIDTH = 32,
    parameter ID_WIDTH   = 4,
    parameter BUF_SIZE   = 16
) (
    input  wire                  clk_i,
    input  wire                  rst_i,

    // Interface Master -> ROB (Requests)
    input  wire [INFO_WIDTH-1:0] master_info_i,
    input  wire                  master_vld_i,

    // Interface ROB -> Slave (Requests)
    output wire [INFO_WIDTH-1:0] slave_info_o,
    output wire                  slave_vld_o,
    input  wire                  slave_rdy_i,
    output wire [ID_WIDTH-1:0]   slave_id_o,

    // Interface Slave -> ROB (Answers out-of-order)
    input  wire [DATA_WIDTH-1:0] slave_data_i,
    input  wire                  slave_vld_i,
    input  wire [ID_WIDTH-1:0]   slave_id_i,

    // Interface ROB -> Master (Answers in-order)
    output reg  [DATA_WIDTH-1:0] master_data_o,
    output reg                   master_vld_o,

    // Buffer status
    output wire                  buf_full_o
);

    // Compute width of the counter (must hold value BUF_SIZE)
    localparam COUNT_WIDTH = $clog2(BUF_SIZE + 1);

    // =========================================================================
    // Inner conditions ROB (Ring buffer)
    // =========================================================================
    reg [DATA_WIDTH-1:0] rob_data  [0:BUF_SIZE-1];
    reg                  rob_valid [0:BUF_SIZE-1]; // Slot is busy
    reg                  rob_done  [0:BUF_SIZE-1]; // Answer from slave recieved

    reg [ID_WIDTH-1:0]    head_ptr;  // Points to oldest transaction
    reg [ID_WIDTH-1:0]    tail_ptr;  // Points to the next free slot
    reg [COUNT_WIDTH-1:0] rob_count; // Quantity of busy slots

    // =========================================================================
    // Inner FIFO for sending requests into Slave
    // =========================================================================
    reg [INFO_WIDTH-1:0]  req_fifo_info [0:BUF_SIZE-1];
    reg [ID_WIDTH-1:0]    req_fifo_id   [0:BUF_SIZE-1];
    reg [ID_WIDTH-1:0]    req_fifo_rd_ptr;
    reg [ID_WIDTH-1:0]    req_fifo_wr_ptr;
    reg [COUNT_WIDTH-1:0] req_fifo_count;

    // Conditions of write and read for inner FIFO
    wire push_req = master_vld_i && !buf_full_o;
    wire pop_req  = slave_vld_o && slave_rdy_i;

    // Output signals for Slave
    assign slave_vld_o  = (req_fifo_count != 0);
    assign slave_info_o = req_fifo_info[req_fifo_rd_ptr];
    assign slave_id_o   = req_fifo_id[req_fifo_rd_ptr];

    // Flag of fullness of ROB
    assign buf_full_o = (rob_count == BUF_SIZE);

    // Condition of sendind answer to Master (oldest transaction finished)
    wire retire_en = rob_valid[head_ptr] && rob_done[head_ptr];

    integer i;

    always @(posedge clk_i) begin
        if (rst_i) begin
            head_ptr        <= 0;
            tail_ptr        <= 0;
            rob_count       <= 0;
            
            req_fifo_rd_ptr <= 0;
            req_fifo_wr_ptr <= 0;
            req_fifo_count  <= 0;

            master_vld_o    <= 1'b0;
            master_data_o   <= {DATA_WIDTH{1'b0}};

            for (i = 0; i < BUF_SIZE; i = i + 1) begin
                rob_valid[i] <= 1'b0;
                rob_done[i]  <= 1'b0;
            end
        end else begin
            // -----------------------------------------------------------------
            // 1. Allocation of request from Master
            // -----------------------------------------------------------------
            if (push_req) begin
                // Reserve slot into ROB
                rob_valid[tail_ptr] <= 1'b1;
                rob_done[tail_ptr]  <= 1'b0;

                // Write request into FIFO for sending into Slave
                req_fifo_info[req_fifo_wr_ptr] <= master_info_i;
                req_fifo_id[req_fifo_wr_ptr]   <= tail_ptr; // Assigned ID

                // Shift pointers (rind buffer)
                tail_ptr        <= (tail_ptr == BUF_SIZE-1) ? 0 : tail_ptr + 1'b1;
                req_fifo_wr_ptr <= (req_fifo_wr_ptr == BUF_SIZE-1) ? 0 : req_fifo_wr_ptr + 1'b1;
            end

            // -----------------------------------------------------------------
            // 2. Handshake with Slave (Reading from inner FIFO)
            // -----------------------------------------------------------------
            if (pop_req) begin
                req_fifo_rd_ptr <= (req_fifo_rd_ptr == BUF_SIZE-1) ? 0 : req_fifo_rd_ptr + 1'b1;
            end

            // Updating counter FIFO
            if (push_req && !pop_req)
                req_fifo_count <= req_fifo_count + 1'b1;
            else if (!push_req && pop_req)
                req_fifo_count <= req_fifo_count - 1'b1;

            // -----------------------------------------------------------------
            // 3. Recieving answers from Save (Out-of-Order)
            // -----------------------------------------------------------------
            if (slave_vld_i) begin
                // Write data to arrived ID (regardless from sequence)
                rob_data[slave_id_i] <= slave_data_i;
                rob_done[slave_id_i] <= 1'b1;
            end

            // -----------------------------------------------------------------
            // 4. Coma back answers of Master (In-Order)
            // -----------------------------------------------------------------
            if (retire_en) begin
                master_vld_o        <= 1'b1;
                master_data_o       <= rob_data[head_ptr]; // Data is registered (delay >= 1 clock)

                // Free slot ROB
                rob_valid[head_ptr] <= 1'b0;
                rob_done[head_ptr]  <= 1'b0;

                head_ptr <= (head_ptr == BUF_SIZE-1) ? 0 : head_ptr + 1'b1;
            end else begin
                master_vld_o <= 1'b0;
            end

            // Update counter of common fill of ROB
            if (push_req && !retire_en)
                rob_count <= rob_count + 1'b1;
            else if (!push_req && retire_en)
                rob_count <= rob_count - 1'b1;
        end
    end

endmodule