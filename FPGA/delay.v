`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2024/09/19 16:21:37
// Design Name: 
// Module Name: delay1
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


module delay # (
 parameter dly_cyc = 4,
 parameter BW = 10)
(
    input wire clk,
    input wire den,
    input wire [BW-1:0] din,
    output wire valid,
    output wire [BW-1:0] dout
    );
    
reg [BW-1:0] din_buf[dly_cyc-1:0];  
reg [dly_cyc-1:0] den_buf;

integer i;

always @ (posedge clk)
begin
   den_buf <= den;
   din_buf[0] <= din;
   for (i=0;i<dly_cyc-1;i=i+1)
   begin
      den_buf[i+1] <= den_buf[i];
      din_buf[i+1] <= din_buf[i];
   end
end

assign valid = den_buf[dly_cyc-1];
assign dout = din_buf[dly_cyc-1]; 
  
endmodule

