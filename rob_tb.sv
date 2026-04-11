`timescale 1ns / 1ps

module rob_tb();

    localparam INFO_WIDTH = 8;
    localparam DATA_WIDTH = 16;
    localparam ID_WIDTH   = 3;
    localparam BUF_SIZE   = 8; // Сделаем 8 для быстрой симуляции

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

    // Инстанцирование DUT (Design Under Test)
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

    // Генерация тактового сигнала
    always #5 clk = ~clk;

    // Замена структуры и очереди на обычные массивы (совместимо с Icarus)
    logic [ID_WIDTH-1:0]   pending_ids   [0:BUF_SIZE-1];
    logic [INFO_WIDTH-1:0] pending_infos [0:BUF_SIZE-1];
    logic [DATA_WIDTH-1:0] expected_data [0:BUF_SIZE-1];
    
    integer pending_count;

    initial begin
        // Включаем генерацию VCD файла для просмотра графиков в GTKWave (по желанию)
        $dumpfile("dump.vcd");
        $dumpvars(0, rob_tb);

        // Инициализация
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

        // --- Тест 1: Заполняем буфер ---
        $display("--- Start Test 1: Fill Buffer ---");
        for (int i = 0; i < BUF_SIZE; i++) begin
            master_info_i = i + 10; // Произвольная информация
            master_vld_i  = 1;
            // Запоминаем, какой ответ мы ожидаем получить в конце
            expected_data[i] = {8'hAA, master_info_i}; 
            #10;
        end
        master_vld_i = 0;

        // Проверяем, что буфер заполнился
        if (buf_full_o) $display("SUCCESS: Buffer is full as expected.");
        else $display("FAIL: Buffer should be full.");
        
        // --- Тест 2: Эмуляция Slave (чтение и Out-of-Order ответ) ---
        $display("--- Start Test 2: Out of order processing ---");
        slave_rdy_i = 1;
        
        // Читаем все запросы из ROB в Slave и сохраняем их в массивы
        while (slave_vld_o && pending_count < BUF_SIZE) begin
            pending_ids[pending_count]   = slave_id_o;
            pending_infos[pending_count] = slave_info_o;
            pending_count++;
            #10;
        end
        slave_rdy_i = 0;

        // Перемешиваем ответы (отвечаем с конца в начало)
        for (int i = pending_count - 1; i >= 0; i--) begin
            slave_data_i = {8'hAA, pending_infos[i]}; // Формируем ответ
            slave_id_i   = pending_ids[i];
            slave_vld_i  = 1;
            #10;
        end
        slave_vld_i = 0;

        // --- Тест 3: Проверка In-Order возврата ---
        $display("--- Start Test 3: Check In-Order return ---");
        for (int i = 0; i < BUF_SIZE; i++) begin
            // Ждем, пока vld станет 1
            while (!master_vld_o) @(posedge clk);
            
            // Как только vld == 1, проверяем данные
            if (master_data_o === expected_data[i]) begin
                $display("SUCCESS: Received data %h in correct order.", master_data_o);
            end else begin
                $display("FAIL: Data mismatch. Expected %h, Got %h", expected_data[i], master_data_o);
            end
            
            // Ждем следующего такта, чтобы не проверять одно и то же значение дважды
            @(posedge clk);
        end

        $display("All tests completed.");
        $finish;
    end
endmodule