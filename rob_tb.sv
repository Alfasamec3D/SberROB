`timescale 1ns / 1ps

module rob_tb();

    localparam INFO_WIDTH = 8;
    localparam DATA_WIDTH = 16;
    localparam ID_WIDTH   = 3;
    localparam BUF_SIZE   = 8; // assign 8 for fast simulation

    logic clk;
    logic rst;

    logic [INFO_WIDTH-1:0] master_info_i;
    logic                  master_vld_i;
    logic [INFO_WIDTH-1:0] slave_info_o;
    logic                  slave_vld_o;
    logic                  slave_rdy_i;
    logic [ID_WIDTH-1:0]   slave_id_o;
    logic [DATA_WIDTH-1:0] slave_data_i;
    logic                  slave_vld_i;
    logic [ID_WIDTH-1:0]   slave_id_i;
    logic [DATA_WIDTH-1:0] master_data_o;
    logic                  master_vld_o;
    logic                  buf_full_o;

    // instantiate DUT (Design Under Test)
    rob #(
        .INFO_WIDTH(INFO_WIDTH),
        .DATA_WIDTH(DATA_WIDTH),
        .ID_WIDTH(ID_WIDTH),
        .BUF_SIZE(BUF_SIZE)
    ) dut (
        .clk_i(clk), .rst_i(rst),
        .master_info_i(master_info_i), .master_vld_i(master_vld_i),
        .slave_info_o(slave_info_o), .slave_vld_o(slave_vld_o), .slave_rdy_i(slave_rdy_i), .slave_id_o(slave_id_o),
        .slave_data_i(slave_data_i), .slave_vld_i(slave_vld_i), .slave_id_i(slave_id_i),
        .master_data_o(master_data_o), .master_vld_o(master_vld_o),
        .buf_full_o(buf_full_o)
    );

    // generating clock signal
    always #5 clk = ~clk;

    
    logic [ID_WIDTH-1:0]   pending_ids   [0:BUF_SIZE-1];
    logic [INFO_WIDTH-1:0] pending_infos [0:BUF_SIZE-1];
    logic [DATA_WIDTH-1:0] expected_data [0:BUF_SIZE-1];
    
    integer pending_count;

    initial begin
        // include generating VCD file for graphics to view in GTKWave
        $dumpfile("dump.vcd");
        $dumpvars(0, rob_tb);

        // Initialisation
        clk = 0;
        rst = 1;
        master_info_i = 0;
        master_vld_i  = 0;
        slave_rdy_i   = 0;
        slave_data_i  = 0;
        slave_vld_i   = 0;
        slave_id_i    = 0;
        pending_count = 0;

        #20 rst = 0;
        #10;

        // --- Test 1: Fill buffer ---
        $display("--- Start Test 1: Fill Buffer ---");
        for (int i = 0; i < BUF_SIZE; i++) begin
            master_info_i = i + 10; // any data
            master_vld_i  = 1;
            // Remember, which answer we expect to get in the end
            expected_data[i] = {8'hAA, master_info_i}; 
            #10;
        end
        master_vld_i = 0;

        // Check that buffer is full
        if (buf_full_o) $display("SUCCESS: Buffer is full as expected.");
        else $display("FAIL: Buffer should be full.");
        
        // --- Test 2: Emulating Slave (reading and out-of-order answer) ---
        $display("--- Start Test 2: Out of order processing ---");
        slave_rdy_i = 1;
        
        // Read all requests from ROB into Slave and save them in arrays
        while (slave_vld_o && pending_count < BUF_SIZE) begin
            pending_ids[pending_count]   = slave_id_o;
            pending_infos[pending_count] = slave_info_o;
            pending_count++;
            #10;
        end
        slave_rdy_i = 0;

        // Mix answers (from end to start)
        for (int i = pending_count - 1; i >= 0; i--) begin
            slave_data_i = {8'hAA, pending_infos[i]}; // Form answer
            slave_id_i   = pending_ids[i];
            slave_vld_i  = 1;
            #10;
        end
        slave_vld_i = 0;

        // --- Test 3: Check in-order answer ---
        $display("--- Start Test 3: Check In-Order return ---");
        for (int i = 0; i < BUF_SIZE; i++) begin
            // wait, till master_vld==1
            while (!master_vld_o) @(posedge clk);
            
            // when master_vld == 1, check data
            if (master_data_o === expected_data[i]) begin
                $display("SUCCESS: Received data %h in correct order.", master_data_o);
            end else begin
                $display("FAIL: Data mismatch. Expected %h, Got %h", expected_data[i], master_data_o);
            end
            
            // Wait next clock, so we do not check one value two times
            @(posedge clk);
        end

        $display("All tests completed.");
        $finish;
    end
endmodule