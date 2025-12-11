/******************************************************************************
* MODULE: spi_slave (V4 - 时序安全版)
* DESCRIPTION: 修复了由于竞争条件导致数据在被锁存前就被清除的严重BUG。
* - V4: 引入中间锁存寄存器 `latched_data_sclk`，确保数据跨时钟域的安全性。
******************************************************************************/
module spi_slave #(
    parameter CMD_WIDTH  = 8,
    parameter DATA_WIDTH = 64
) (
    // 系统主时钟和复位
    input  wire clk,
    input  wire rst_n,

    // 来自MCU的异步SPI信号
    input  wire sclk,
    input  wire mosi,
    input  wire cs_n,
    output reg  miso,

    // 连接到FPGA内部逻辑的接口
    input  wire [DATA_WIDTH-1:0] data_to_miso,
    output reg  [CMD_WIDTH-1:0]  cmd_out,
    output reg  [DATA_WIDTH-1:0] data_out,
    output reg                   data_valid
);

    localparam TOTAL_BITS = CMD_WIDTH + DATA_WIDTH;

    // === 第1部分: sclk时钟域下的逻辑 ===
    reg [TOTAL_BITS-1:0] shift_reg_sclk;
    reg [DATA_WIDTH-1:0] miso_shift_reg;
    
    // (NEW) 中间寄存器，用于在cs_n上升沿时安全地锁存接收到的数据
    reg [TOTAL_BITS-1:0] latched_data_sclk; 

    // always块 1: 处理输入 (MOSI)。只在sclk上升沿工作。
    always @(posedge sclk or posedge cs_n) begin
        if (cs_n) begin
            // 当cs_n变高时，将接收到的完整数据锁存到中间寄存器
            latched_data_sclk <= shift_reg_sclk;
        end else begin
            shift_reg_sclk <= {shift_reg_sclk[TOTAL_BITS-2:0], mosi};
        end
    end

    // always块 2: 处理输出 (MISO)。只在sclk下降沿工作。
    always @(negedge sclk or posedge cs_n) begin
        if (cs_n) begin
            miso_shift_reg <= data_to_miso;
            miso <= 1'b0;
        end else begin
            miso <= miso_shift_reg[DATA_WIDTH-1];
            miso_shift_reg <= {miso_shift_reg[DATA_WIDTH-2:0], 1'b0};
        end
    end

    // === 第2部分: 跨时钟域信号传递 (CDC) ===
    reg cs_n_sync1, cs_n_sync2;
    always @(posedge clk) begin
        cs_n_sync1 <= cs_n;
        cs_n_sync2 <= cs_n_sync1;
    end

    wire cs_n_rising_edge = ~cs_n_sync2 & cs_n_sync1;

    // === 第3部分: clk时钟域下的逻辑 (数据锁存) ===
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            data_valid <= 1'b0;
            cmd_out    <= 0;
            data_out   <= 0;
        end else begin
            data_valid <= 1'b0;
            
            if (cs_n_rising_edge) begin
                // (FIXED) 从安全的中间寄存器读取数据，而不是从可能已被清除的移位寄存器
                cmd_out    <= latched_data_sclk[TOTAL_BITS-1 -: CMD_WIDTH];
                data_out   <= latched_data_sclk[DATA_WIDTH-1:0];
                data_valid <= 1'b1;
            end
        end
    end

endmodule