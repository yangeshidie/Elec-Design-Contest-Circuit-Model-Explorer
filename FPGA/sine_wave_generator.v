`timescale 1ns / 1ps

// =======================================================================
// MODULE: sine_wave_generator (Fully Refactored to Single Clock Domain)
//
// DESCRIPTION: 本版本将整个设计（NCO和正交解调器）完全统一到单一的
//              50MHz `nco_clk` 时钟域下。所有跨时钟域（CDC）逻辑均被移除，
//              取而代之的是一个同步的 `calc_enable` 信号，用于控制解调器的
//              计算速率。这种设计从根本上消除了亚稳态风险，确保了时序的
//              鲁棒性和可预测性。
//
// 主要修改:
// 1. **单一时钟源**: 直接使用50MHz输入`clk`作为`nco_clk`，不再需要PLL/clk_wiz。
// 2. **移除ADC时钟生成**: 删除了500kHz `adc_sample_clk`的生成逻辑。
// 3. **引入计算使能(calc_enable)**: 生成一个500kHz的单周期脉冲`calc_enable`，
//    用于触发解调器的每一次计算。
// 4. **简化接口**: 解调器的所有输入（包括参考信号和ADC数据）和输出都与
//    NCO在同一个时钟域，可以直接连接，无需任何同步器。
// 5. **保留健壮SPI**: 采纳了您提供的带有输入寄存器的SPI处理逻辑，防止竞争条件。
// =======================================================================
module sine_wave_generator (
    input  wire clk,         // 50MHz主时钟
    input  wire rst_n,       // 异步低有效复位

    // SPI接口
    input  wire spi_sclk,
    input  wire spi_mosi,
    output wire spi_miso,
    input  wire spi_cs_n,

    input wire[17:0] coef,

    // DAC接口
    output wire [9:0] dac_out,
    output reg [1:0] LMS_Control,
    output reg LMS_read
);

    reg [17:0] coef_reg[62:0];
    // --- 固定参数 ---
    localparam integer ACCUM_WIDTH     = 40;
    localparam integer LUT_ADDR_WIDTH  = 10;
    localparam integer DAC_DATA_WIDTH  = 10;
    localparam integer AMP_REG_WIDTH   = 16;
    localparam integer PHASE_REG_WIDTH = 16;
    wire [9:0] adc_in;           // 10位无符号ADC数据
    wire       adc_sample_clk;   // **端口保留，现作为采样时钟输出(50MHz)**
    wire       dac_clk;
    // --- 主时钟 (单一时钟域核心) ---
    wire nco_clk;
    assign nco_clk = clk;     // 【关键】直接使用50MHz输入时钟作为系统唯一时钟
    assign dac_clk = nco_clk;
    assign adc_sample_clk = nco_clk; // 【关键】FPGA向ADC提供50MHz主时钟进行采样
    assign adc_in = 0;
    assign adc_sample_clk = 0;

    // --- 500kHz 计算使能信号生成 (基于50MHz时钟) ---
    // 50MHz / 500kHz = 100
    localparam integer DIVIDE_FACTOR = 100; 
    reg [$clog2(DIVIDE_FACTOR)-1:0] enable_counter;
    wire calc_enable;

    always @(posedge nco_clk or negedge rst_n) begin
        if (!rst_n) begin
            enable_counter <= 0;
        end else begin
            if (enable_counter == DIVIDE_FACTOR - 1) begin
                enable_counter <= 0;
            end else begin
                enable_counter <= enable_counter + 1;
            end
        end
    end
    assign calc_enable = (enable_counter == DIVIDE_FACTOR - 1);


    // --- SPI从机 (完全按照您提供的健壮版本) ---
    wire [7:0]  spi_cmd;
    wire [63:0] spi_data_in;
    wire        spi_write_valid;
    reg  [63:0] spi_bulk_data_out; // MISO输出数据寄存器

    // 您提供的SPI输入流水线寄存器，确保时序稳定
    reg [7:0]  spi_cmd_reg;                                  
    reg [63:0] spi_data_in_reg;                              
    reg        spi_write_valid_reg; 
    reg LMS_Coef_Load;

    integer cnt;
    integer cnt_send;

    always @(posedge nco_clk or negedge rst_n) begin 
        if (!rst_n) begin  
            cnt <= 0;
        end else if(LMS_read == 1 && cnt < 63) begin
            coef_reg[cnt] <= coef;
            cnt <= cnt + 1;
        end else begin
            cnt <= 0;
        end
    end

    always @(posedge nco_clk or negedge rst_n)begin
        if (!rst_n) begin
            LMS_Coef_Load <= 0;
            cnt_send <= 0;
        end else if (LMS_Coef_Load == 1)begin
            spi_bulk_data_out <= {47'b0 , coef_reg[cnt_send]};
            cnt_send <= cnt_send + 1;
            LMS_Coef_Load <= 0;
        end else if (cnt_send == 63)begin
            cnt_send <= 0;
        end 
    end
                                                             
    always @(posedge nco_clk or negedge rst_n) begin         
        if (!rst_n) begin                                    
            spi_write_valid_reg <= 1'b0;                     
        end else begin                                       
            spi_write_valid_reg <= spi_write_valid;          
            if (spi_write_valid) begin                       
                spi_cmd_reg <= spi_cmd;                      
                spi_data_in_reg <= spi_data_in;              
            end                                              
        end                                                  
    end
    
    spi_slave #(.CMD_WIDTH(8), .DATA_WIDTH(64)) spi_inst (
        .clk(nco_clk), .rst_n(rst_n),
        .sclk(spi_sclk), .mosi(spi_mosi), .cs_n(spi_cs_n),
        .miso(spi_miso), 
        .data_to_miso(spi_bulk_data_out),
        .cmd_out(spi_cmd), .data_out(spi_data_in), .data_valid(spi_write_valid)
    );

    // --- 控制与工作寄存器 ---
    reg [ACCUM_WIDTH-1:0] phase_increment_active;
    reg [ACCUM_WIDTH-1:0] phase_offset_active;
    reg signed [AMP_REG_WIDTH-1:0] amp_reg_active;
    reg trigger_demod_reset; // 同步的解调器复位/启动信号

    // 用于Hz到相位增量转换的定点数参数
    // 计算公式: (2^ACCUM_WIDTH / NCO_CLK_FREQ) * 2^FRAC_BITS
    // (2^40 / 50e6) * 2^16 = 21990.23 * 65536 = 1441151880.7
    localparam [47:0] FREQ_HZ_SCALE_FACTOR = 48'd2814750; 
    localparam integer FREQ_FRAC_BITS = 6;                 

    // --- SPI命令处理 (使用寄存后的稳定信号) ---
    always @(posedge nco_clk or negedge rst_n) begin
        if (!rst_n) begin
            // 复位所有相关寄存器
            phase_increment_active <= (32'd20000 * FREQ_HZ_SCALE_FACTOR) >>> (FREQ_FRAC_BITS);
            phase_offset_active    <= 0;
            amp_reg_active         <= 16'd32767;
            trigger_demod_reset    <= 1'b0;
        end else if(cnt >= 63) begin
            LMS_read <= 0;
        end else begin
            trigger_demod_reset <= 1'b0; // 脉冲信号，默认为低

            if (spi_write_valid_reg) begin // 【关键】使用寄存后的valid信号
                case (spi_cmd_reg) // 【关键】使用寄存后的cmd信号
                    8'h01: begin 
                        phase_increment_active <= (spi_data_in_reg[31:0]*FREQ_HZ_SCALE_FACTOR) >>> (FREQ_FRAC_BITS); 
                        trigger_demod_reset <= 1'b1; // 当设置新频率时，触发一次新的积分
                    end
                    8'h02: begin 
                        amp_reg_active <= spi_data_in_reg[AMP_REG_WIDTH-1:0];  
                    end
                    8'h03: begin
                        phase_offset_active <= {spi_data_in_reg[PHASE_REG_WIDTH-1:0], 24'b0};
                    end
                    8'h04: begin  //reset
                        LMS_Control <= 0;
                    end
                    8'h05: begin  //study
                        LMS_Control <= 3;
                    end
                    8'h06: begin
                        LMS_Control <= 1;
                        LMS_read <= 1;
                    end
                    8'h07: begin
                        LMS_read <= 1;
                    end
                    8'h08: begin
                        LMS_Coef_Load <= 1;
                    end
                    // h12命令不再需要，MISO数据在解调完成后自动更新
                    default: ;
                endcase
            end
        end
    end

    // --- NCO & 波形生成流水线 ---
    reg [ACCUM_WIDTH-1:0] phase_accumulator;
    always @(posedge nco_clk or negedge rst_n) begin
        if (!rst_n)
            phase_accumulator <= 0;
        else
            phase_accumulator <= phase_accumulator + phase_increment_active;
    end

    reg signed [DAC_DATA_WIDTH-1:0] sine_lut [0:(1 << LUT_ADDR_WIDTH)-1];
    initial $readmemh("sine_bipolar.mem", sine_lut);

    localparam signed [AMP_REG_WIDTH:0]  ROUND_CONST = 1 << (AMP_REG_WIDTH - 1);
    localparam signed [DAC_DATA_WIDTH:0] DC_OFFSET   = 1 << (DAC_DATA_WIDTH - 1);

    // --- Sine流水线 ---
    reg [ACCUM_WIDTH-1:0] p1_phase_addr;
    wire [LUT_ADDR_WIDTH-1:0] lut_addr;
    always @(posedge nco_clk) p1_phase_addr <= phase_accumulator + phase_offset_active;
    assign lut_addr = p1_phase_addr[ACCUM_WIDTH-1 -: LUT_ADDR_WIDTH];

    reg signed [DAC_DATA_WIDTH-1:0] p2_lut_val;
    always @(posedge nco_clk) p2_lut_val <= sine_lut[lut_addr];

    reg signed [DAC_DATA_WIDTH + AMP_REG_WIDTH - 1:0] p3_mul_result;
    always @(posedge nco_clk) p3_mul_result <= p2_lut_val * amp_reg_active * 2; // 移除了"*2"

    reg signed [DAC_DATA_WIDTH-1:0] p4_scaled;
    always @(posedge nco_clk) p4_scaled <= (p3_mul_result + ROUND_CONST) >>> AMP_REG_WIDTH;

    reg [DAC_DATA_WIDTH-1:0] p5_dac_out;
    always @(posedge nco_clk) p5_dac_out <= p4_scaled + DC_OFFSET;
    assign dac_out = p5_dac_out;

endmodule