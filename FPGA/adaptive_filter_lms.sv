`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2025/07/31 13:31:34
// Design Name: 
// Module Name: adaptive_filter_lms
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

`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2025/07/31 13:31:34
// Design Name: 
// Module Name: adaptive_filter_lms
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


module adaptive_filter_lms(
    input wire clk,
    input wire rst,
    input wire train,
    input wire den,
    input wire [15:0] din,
    input wire signed[31:0] exp,
    output wire [15:0] dout,
    input wire read_coef,
    output reg valid_coef_rd,
    output reg [17:0] coef_rd
    );

parameter M = 63;     // 滤波器系数个数
parameter N = 66;     // 移位寄存器个数

reg signed [15:0] x_buf[N-1:0];
reg signed [17:0] coef[M-1:0];
reg signed [47:0] adp[M-1:0];
wire signed [15:0] coef_delta[M-1:0];
reg signed [33:0] mult_result[M-1:0];
reg signed [33:0] L1[15:0];
reg signed [33:0] L2[3:0];
reg signed [33:0] L3;
reg signed [33:0] error;
reg signed [33:0] exp_d[4:0];


assign dout = L3[32:17];




reg valid_x_buf;
reg valid_mult;
reg valid_add_L1;
reg valid_add_L2;
reg valid_add_L3;
reg valid_error;
reg valid_adp;
reg valid_coef;

reg read_coef_d;
reg [17:0] coef_temp[M-1:0];

genvar i;

generate
   for (i=0;i<M;i=i+1) begin
      assign coef_delta[i] = $signed(adp[i][47:32]);
   end
endgenerate

reg [1:0] state;
reg [5:0] index;
parameter s0 = 2'd0;
parameter s1 = 2'd1;
parameter s2 = 2'd2;
parameter s3 = 2'd3;

always @ (posedge clk)
begin
   if (rst) begin
      read_coef_d <= 0;
      valid_coef_rd <= 0;
      state <= s0;
   end
   else begin
      read_coef_d <= read_coef;
      case (state)
         s0 : begin
            valid_coef_rd <= 0;
            if (read_coef && ~read_coef_d) begin
               state <= s1;
               index = 6'd0;
               for (int i = 0;i < M;i=i+1) begin
                  coef_temp[i] <= coef[i];
               end
            end
         end
         s1 : begin
            valid_coef_rd <= 1;
            coef_rd <= coef_temp[index];
            index = index + 6'd1;
            if (index == 6'd63) begin
               state <= s0;
            end
         end
      endcase 
   end
end


// 自适应滤波器
always @ (posedge clk)
begin
   if (rst) begin
      valid_x_buf <= 0;
      valid_mult <= 0;
      valid_add_L1 <= 0;
      valid_add_L2 <= 0;
      valid_add_L3 <= 0;
      valid_error <= 0;
      valid_adp <= 0;
      valid_coef <= 0;
      for (int i = 0;i < N;i=i+1) begin
         x_buf[i] <= 'd0;
      end
      for (int i = 0;i < M;i=i+1) begin
         adp[i] <= 'd0;
//         adp_t[i] <= 'd0;
         coef[i] <= 'd0;
      end
      error <= 'd0;
      exp_d[0] <= 'd0;
      exp_d[1] <= 'd0;
      exp_d[2] <= 'd0;
      exp_d[3] <= 'd0;
      exp_d[4] <= 'd0;
 
      for (int i=0;i<M;i=i+1) begin
         mult_result[i] <= 'd0;
      end
      for (int i=0;i<16;i=i+1) begin
         L1[i] <= 'd0;
      end
      
      L2[0] <= 'd0;
      L2[1] <= 'd0;
      L2[2] <= 'd0;
      L2[3] <= 'd0;
         
      L3 <= 'd0;
      
   end
   else begin
      // 输入数据进入移位寄存器，期望输出同步延时
      if (den) begin
         valid_x_buf <= 1;     // valid_x_buf==1时，exp_d[0]有效，x_buf[0]有效
         x_buf[0] <= din;
         for (int i = 1;i<N;i=i+1) begin
            x_buf[i] <= x_buf[i-1];
         end
         exp_d[0] <= exp;
         exp_d[1] <= exp_d[0];
         exp_d[2] <= exp_d[1];
         exp_d[3] <= exp_d[2];
         exp_d[4] <= exp_d[3];
      end
      else begin
         valid_x_buf <= 0;
      end
      
      // 移位寄存器中的数据乘以加权系数
      if (valid_x_buf) begin
         valid_mult <= 1;      // valid_mult==1时，exp_d[1]有效，x_buf[1]有效
         for (int i=0;i<M;i=i+1) begin
            mult_result[i] <= x_buf[i]*coef[i];
         end
      end
      else begin
         valid_mult <= 0;
      end
      
      // 第一级相加
      if (valid_mult) begin
         valid_add_L1 <= 1;     // valid_add_L1==1时，exp_d[2]有效，x_buf[2]有效
         L1[00] <= mult_result[00] + mult_result[01] + mult_result[02] + mult_result[03];
         L1[01] <= mult_result[04] + mult_result[05] + mult_result[06] + mult_result[07];
         L1[02] <= mult_result[08] + mult_result[09] + mult_result[10] + mult_result[11];
         L1[03] <= mult_result[12] + mult_result[13] + mult_result[14] + mult_result[15];
         L1[04] <= mult_result[16] + mult_result[17] + mult_result[18] + mult_result[19];
         L1[05] <= mult_result[20] + mult_result[21] + mult_result[22] + mult_result[23];
         L1[06] <= mult_result[24] + mult_result[25] + mult_result[26] + mult_result[27];
         L1[07] <= mult_result[28] + mult_result[29] + mult_result[30] + mult_result[31];
         L1[08] <= mult_result[32] + mult_result[33] + mult_result[34] + mult_result[35];     
         L1[09] <= mult_result[36] + mult_result[37] + mult_result[38] + mult_result[39];
         L1[10] <= mult_result[40] + mult_result[41] + mult_result[42] + mult_result[43];
         L1[11] <= mult_result[44] + mult_result[45] + mult_result[46] + mult_result[47]; 
         L1[12] <= mult_result[48] + mult_result[49] + mult_result[50] + mult_result[51];     
         L1[13] <= mult_result[52] + mult_result[53] + mult_result[54] + mult_result[55];
         L1[14] <= mult_result[56] + mult_result[57] + mult_result[58] + mult_result[59];
         L1[15] <= mult_result[60] + mult_result[61] + mult_result[62] + mult_result[63]; 
      end
      else begin
         valid_add_L1 <= 0;
      end
      
      // 第二级相加
      if (valid_add_L1) begin
         valid_add_L2 <= 1;      // valid_add_L2==1时，exp_d[3]有效，x_buf[3]有效
         L2[0] <= L1[00] + L1[01] + L1[02] + L1[03];
         L2[1] <= L1[04] + L1[05] + L1[06] + L1[07];
         L2[2] <= L1[08] + L1[09] + L1[10] + L1[11];
         L2[3] <= L1[12] + L1[13] + L1[14] + L1[15];
      end
      else begin
         valid_add_L2 <= 0;
      end    
      
      // 第三级相加
      if (valid_add_L2) begin
         valid_add_L3 <= 1;     // valid_add_L3==1时，exp_d[4]有效，x_buf[4]有效
         L3 <= L2[0] + L2[1] + L2[2] + L2[3];
      end
      else begin
         valid_add_L3 <= 0;
      end      
         
      // 误差
      if (valid_add_L3) begin
         valid_error <= 1;     // valid_error==1时，x_buf[5]有效
         error <= exp_d[0] - L3;
      end
      else begin
         valid_error <= 0;
      end
      
      if (valid_error) begin
         valid_adp <= 1;           // valid_adp==1时，adp有效
         for (int i=0;i<M;i++) begin
            adp[i] <= x_buf[i]*error;
         end
      end
      else begin
         valid_adp <= 0;
      end
      
      if (train) begin
         if (valid_adp) begin
            valid_coef <= 1;
            for (int i=0;i<M;i++) begin
               coef[i] <= coef[i] + coef_delta[i];
            end
         end
         else begin
            valid_coef <= 0;
         end   
      end
   end
end    


ila_adaptive_filter_lms ila_adaptive_filter_lms_u (
	.clk(clk), // input wire clk


	.probe0(train), // input wire [0:0]  probe0  
	.probe1(den), // input wire [0:0]  probe1 
	.probe2(din), // input wire [15:0]  probe2 
	.probe3(exp), // input wire [31:0]  probe3 
	.probe4(dout), // input wire [15:0]  probe4 
	.probe5(coef[8]), // input wire [17:0]  probe5 
	.probe6(coef[16]), // input wire [17:0]  probe6 
	.probe7(coef[32]) // input wire [17:0]  probe7
);

endmodule




//module adaptive_filter_lms(
//    input clk,
//    input rst,
//    input den,
//    input [15:0] din,
//    input [31:0] exp,
//    output [15:0] dout
//    );

//parameter M = 48;     // 滤波器系数个数
//parameter N = 56;     // 移位寄存器个数

//reg signed [15:0] x_buf[N-1:0];
//reg signed [15:0] coef[M-1:0];
//reg signed [31:0] mult_result[M-1:0];
//reg signed [31:0] L1[11:0];
//reg signed [31:0] L2[2:0];
//reg signed [31:0] L3;
//reg signed [31:0] error;
//wire signed [15:0] dout_adaptive_filter;

//assign dout = L3[30:15];

//reg signed [47:0] adp[0:N-1];
//reg signed [15:0] adp_t[0:N-1];


//always@ (*)
//begin
//   for (int i=0;i<N;i=i+1) begin
//      adp[i] <= x_buf[i]*error;
//      adp_t[i] = $signed(adp[i][47:32]);
//   end
//end


   



//// 自适应滤波器
//always @ (posedge clk)
//begin
//   if (rst) begin
//      for (int i = 0;i < N;i=i+1) begin
//         x_buf[i] <= 'd0;
//      end
//      for (int i = 0;i < M;i=i+1) begin
//         coef[i] <= 'd0;
//      end
//      error <= 'd0;
//      for (int i=0;i<M;i=i+1) begin
//         mult_result[i] <= 'd0;
//      end
//      for (int i=0;i<12;i=i+1) begin
//         L1[i] <= 'd0;
//      end
      
//      L2[0] <= 'd0;
//      L2[1] <= 'd0;
//      L2[2] <= 'd0;
         
//      L3 <= 'd0;
      
//   end
//   else begin
//      // 输入数据移位
//      if (den) begin
//         x_buf[0] <= din;
//         for (int i = 1;i<N;i=i+1) begin
//            x_buf[i] <= x_buf[i-1];
//         end
         
//         for (int i=0;i<M;i=i+1) begin
//            mult_result[i] <= x_buf[i]*coef[i];
//         end

//         L1[00] <= mult_result[00] + mult_result[01] + mult_result[02] + mult_result[03];
//         L1[01] <= mult_result[04] + mult_result[05] + mult_result[06] + mult_result[07];
//         L1[02] <= mult_result[08] + mult_result[09] + mult_result[10] + mult_result[11];
//         L1[03] <= mult_result[12] + mult_result[13] + mult_result[14] + mult_result[15];
//         L1[04] <= mult_result[16] + mult_result[17] + mult_result[18] + mult_result[19];
//         L1[05] <= mult_result[20] + mult_result[21] + mult_result[22] + mult_result[23];
//         L1[06] <= mult_result[24] + mult_result[25] + mult_result[26] + mult_result[27];
//         L1[07] <= mult_result[28] + mult_result[29] + mult_result[30] + mult_result[31];
//         L1[08] <= mult_result[32] + mult_result[33] + mult_result[34] + mult_result[35];     
//         L1[09] <= mult_result[36] + mult_result[37] + mult_result[38] + mult_result[39];
//         L1[10] <= mult_result[40] + mult_result[41] + mult_result[42] + mult_result[43];
//         L1[11] <= mult_result[44] + mult_result[45] + mult_result[46] + mult_result[47];
         
//         L2[0] <= L1[00] + L1[01] + L1[02] + L1[03];
//         L2[1] <= L1[04] + L1[05] + L1[06] + L1[07];
//         L2[2] <= L1[08] + L1[09] + L1[10] + L1[11];
         
//         L3 <= L2[0] + L2[1] + L2[2];
         
//         error <= exp - L3;
         
//         for (int i=0;i<M;i++) begin
//            coef[i] <= coef[i] +  adp_t[i+5];
//         end
//      end
//   end
//end    
//endmodule
