`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2025/07/29 21:02:28
// Design Name: 
// Module Name: Top
// Project Name: 
// Target Devices: 
// Tool Versions: 
// Description: 
// 
// Dependencies: 
// 
// Revision:
// Revision 0.01 - File Created
// Additional Comments:
// 
//////////////////////////////////////////////////////////////////////////////////
`default_nettype none
module Top(
input wire clk_50M,
input wire rst_n,
input wire [9:0]AD_data1,
input wire [9:0]AD_data2,

input  wire spi_sclk,
input  wire spi_mosi,
output wire spi_miso,
input  wire spi_cs_n,

output wire [9:0]DA_data1,
output wire [9:0]DA_data2,
output wire DA_clock1,
output wire DA_clock2,

output wire AD_clock1,
output wire AD_clock2,
output wire AD_OE1,
output wire AD_OE2
    );

wire clk_25M;//AD²ÉÑùÂÊÉèÖÃÎª40MHz£¬50MHz»áÓÐºÜ´óµÄÃ«´Ì
wire locked;
pll u0_pll
   (
    .clk_out1(clk_25M),     // output clk_out1
    .reset(~rst_n),          // input reset
    .locked(locked),        // output locked
    .clk_in1(clk_50M));     // input clk_in1


assign AD_OE1 = 1'b0;
assign AD_OE2 = 1'b0;
assign AD_clock1 = clk_25M;
assign AD_clock2 = clk_25M;

assign DA_clock1 = clk_25M;
assign DA_clock2 = clk_25M;
//assign DA_data1 = temp_DA_data;

sine_wave_generator sine_wave_generator(
    .clk(clk_25M),         // 50MHz主时钟
    .rst_n(rst_n),       // 异步低有效复位

    // SPI接口
    .spi_sclk(spi_sclk),
    .spi_mosi(spi_mosi),
    .spi_miso(spi_miso),
    .spi_cs_n(spi_cs_n),

    // DAC接口
    .dac_out(DA_data2),
    .LMS_Control(LMS_Control),
    .LMS_read(LMS_read)
);


wire [31:0] exp;
reg [13:0] addra;
wire [15:0] noise;
wire [15:0] dout_adp;
wire [15:0] din_adp;
wire den_adp;
wire rst_n_vio;
wire valid_unknown;
wire [31:0] dout_unknown;
wire [9:0] exp_100;

wire train;
reg addra_en;
reg [7:0] cnt;
wire [1:0] LMS_Control;
wire LMS_read;

always @(posedge clk_25M)
begin
   if (~rst_n_vio) begin
      addra <= 'd0;
      addra_en <= 0;
      cnt <= 'd0;
   end
   else begin
      if (cnt == 8'd24) begin
         cnt <= 'd0;
         addra_en <= 1;
      end
      else begin
         addra_en <= 0;
         cnt <= cnt + 'd1;
      end
      if (addra_en) begin
         addra <= addra + 14'd1;
      end
   end
end

rom_noise rom_noise_u (
  .clka(clk_25M),    // input wire clka
  .addra(addra),  // input wire [13 : 0] addra
  .douta(noise)  // output wire [15 : 0] douta
);


assign exp = {exp_100,22'd0};

assign din_adp = (train == 1) ? noise : exp[31:16];
assign DA_data1 = (train == 1) ? {~noise[15],noise[14:6]} : {~dout_adp[15],dout_adp[14:6]} ;

wire signed [9:0] temp1;
reg signed [9:0] temp2;

assign temp1 = $signed({~AD_data1[9],AD_data1[8:0]});

always @ (posedge clk_25M)
begin
   if (temp1 == $signed(-10'd512)) begin
      temp2 <= $signed(10'd511);
   end
   else begin
      temp2 <= -temp1;
   end
end


delay  # (.dly_cyc(60),.BW(10)) delay_u
(
    .clk(clk_25M),
    .den(addra_en),
    .din(temp2),
    .valid(),
    .dout(exp_100)
    );



//// Î´ÖªÂË²¨Æ÷    
//fir_unknown fir_unknown_u (
//  .aresetn(rst_n_vio),                        // input wire aresetn
//  .aclk(clk_25M),                              // input wire aclk
//  .s_axis_data_tvalid(den_adp),  // input wire s_axis_data_tvalid
//  .s_axis_data_tready(),  // output wire s_axis_data_tready
//  .s_axis_data_tdata(din_adp),    // input wire [15 : 0] s_axis_data_tdata
//  .m_axis_data_tvalid(valid_unknown),  // output wire m_axis_data_tvalid
//  .m_axis_data_tdata(dout_unknown)    // output wire [31 : 0] m_axis_data_tdata
//); 


reg read_coef;
wire [17:0] coef_rd;
wire valid_coef_rd;

assign rst_n_vio = LMS_Control[0];
assign train = LMS_Control[1];

always @ (posedge clk_25M) begin
   integer cnt_temp;
   cnt_temp <= 0;
   if (LMS_read == 1 && cnt_temp != 64) begin
      read_coef <= 1;
      cnt_temp <= cnt_temp + 1;
   end else begin
      read_coef <= 0;
      cnt_temp <= 0;
   end
end


//vio_0 vio_0_u (
//  .clk(clk_25M),                // input wire clk
//  .probe_out0(rst_n_vio),  // output wire [0 : 0] probe_out0
//  .probe_out1(read_coef),  // output wire [0 : 0] probe_out1
//  .probe_out2(train)  // output wire [0 : 0] probe_out2
//);


// ×ÔÊÊÓ¦ÂË²¨Æ÷    
adaptive_filter_lms adaptive_filter_lms_u(
    .clk(clk_25M),
    .rst(~rst_n_vio),
    .train(train),
    .den(addra_en),
    .din(din_adp),
    .exp(exp),           // ÆÚÍûÐÅºÅ
    .dout(dout_adp),
    .read_coef(read_coef),
    .valid_coef_rd(valid_coef_rd),
    .coef_rd(coef_rd)
    );
    
 
ila_top ila_top_u (
	.clk(clk_25M), // input wire clk


	.probe0(den_adp), // input wire [0:0]  probe0  
	.probe1(rst_n_vio), // input wire [0:0]  probe1 
	.probe2(din_adp), // input wire [15:0]  probe2 
	.probe3(dout_adp), // input wire [15:0]  probe3 
	.probe4(exp_100), // input wire [9:0]  probe4 
	.probe5(DA_data1), // input wire [9:0]  probe5
	.probe6(addra_en), // input wire [0:0]  probe5
	.probe7(valid_coef_rd), // input wire [0:0]  probe7 
	.probe8(coef_rd) // input wire [17:0]  probe8
);


endmodule
