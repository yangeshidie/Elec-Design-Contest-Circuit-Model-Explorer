`timescale 1ns / 1ps
//////////////////////////////////////////////////////////////////////////////////
// Company: 
// Engineer: 
// 
// Create Date: 2025/07/29 21:25:59
// Design Name: 
// Module Name: uart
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

module uart(
    input  wire s_axi_aclk,
    input  wire s_axi_aresetn,
    input  wire rx,
	input  wire [26:0]frequency,
	input  wire fre_valid, 
    
	output wire tx,
    output wire[7:0] uart_rdata,  //接收到的数据
    output wire rece_flag
);
/*******************************************************************************
    AXI读-数据提取
*******************************************************************************/  


//写地址
wire  [3:0]           	s_axi_awaddr  ;  //input 	主机写地址
wire                  	s_axi_awvalid ;  //input	主机写地址有效
wire                  	s_axi_awready ;  //output	从机准备接收写地址
//写数据                                
wire  [31:0]           	s_axi_wdata   ;  //input 	主机写数据
wire  [3:0]           	s_axi_wstrb   ;  //input 	
wire                  	s_axi_wvalid  ;  //input 	主机写数据有效
wire                 	s_axi_wready  ;  //output	从机准备接收写数据
//写响应                               ; 
wire [1:0]           	s_axi_bresp   ;  //output	从机写响应
wire                  	s_axi_bvalid  ;  //output	从机写入响应有效
wire                 	s_axi_bready  ;  //input 	主机响应准备就绪
//读地址                                
reg  [3:0]          	s_axi_araddr  ;  //input 	主机读地址
reg                  	s_axi_arvalid ;  //input 	主机读地址有效
wire                 	s_axi_arready ;  //output	从机准备接收读地址
//读数据                               
wire [31:0]          	s_axi_rdata   ;  //output	从机返回的数据
wire [1:0]           	s_axi_rresp   ;  //output	
wire                  	s_axi_rvalid  ;  //output	从机返回数据有效
reg                 	s_axi_rready  ;  //input 	主机准备接收数据
wire                    interrupt;

assign					s_axi_wstrb = 4'b1111;


/*******************************************************************************
    AXI读
*******************************************************************************/  
//状态机
reg		[1:0]	AXI_R_STATE		= 2'd0 	;
localparam		AXI_R_ADD		= 2'd0	,			//读地址
				AXI_R_DATA		= 2'd1	,			//读数据
				AXI_R_DONE		= 2'd2	;			//读完成

//读取的数据
reg		[31:0]	rdata			= 32'd0 ;
assign	uart_rdata				= rdata[7:0];


//读地址
always@(posedge	s_axi_aclk or negedge s_axi_aresetn)
begin
	if(!s_axi_aresetn)
	begin
		s_axi_arvalid   <= 1'b0;	
		s_axi_araddr	<= 4'h0;
		s_axi_rready	<= 1'b0;
		AXI_R_STATE		<= AXI_R_ADD;
	end
	else 
	begin
		case(AXI_R_STATE)	
			AXI_R_ADD :begin	
						s_axi_araddr 	<= 4'h0 ;					
						s_axi_arvalid 	<= 1'b1;						
						AXI_R_STATE 	<= (s_axi_arready==1'b1)? AXI_R_DATA : AXI_R_ADD;
				end	
			AXI_R_DATA:begin
						//s_axi_araddr	<= 4'h000;
						s_axi_arvalid	<= 1'b0;
						s_axi_rready	<= 1'b1;
						AXI_R_STATE 	<= (s_axi_rvalid ==1'b1)? AXI_R_DONE : AXI_R_DATA;
				end
			AXI_R_DONE :begin
						s_axi_rready	<= 1'b0;
						AXI_R_STATE		<=	AXI_R_ADD;
				end
		endcase
	end
end

always@(posedge	s_axi_aclk or negedge s_axi_aresetn)//时钟上升沿读
begin
	if(!s_axi_aresetn)
		rdata <= 32'd0;
	else
		rdata <= (s_axi_rvalid == 1)?s_axi_rdata : rdata;
end

assign rece_flag = s_axi_rvalid & s_axi_rready & (s_axi_rresp == 2'b0);//主机成功读取了数据

/*******************************************************************************
得到的发送的数据帧
*******************************************************************************/  
parameter Frame_Header = 8'h55;
parameter Frequency_Header = 8'h00;
parameter Amplitude_Header = 8'h01;
parameter Frame_Talier = 8'h0A;
//parameter frequency = 27'd123456;仿真时所有量都是未知，always @(*)块仅在输入变化时触发

integer i;
reg [26:0] temp;
reg [7:0]trans_data[15:0];//最多缓存16个数据发送
reg [3:0]trans_data_idx;


always @(*) begin
    temp = frequency;
	trans_data[0] = Frame_Header;
    trans_data[1] = Frequency_Header;

    for (i = 0; i < 13 ; i = i + 1) begin
        trans_data[14-i] = (temp % 10) + 8'h30;  // 转换为ASCII
        temp = temp / 10;                    // 移除最低位
    end
	trans_data[15] = Frame_Talier;
end


/*******************************************************************************
AXI写
*******************************************************************************/  
//状态机
reg		[1:0]	AXI_W_STATE		= 3'd0 	;
localparam		AXI_W_IDLE		= 3'd0	,		
				AXI_W_ADD_DATA  = 3'd1	,		//写地址以及数据，手册要求地址通道和数据通道同时有效
				AXI_W_ACK		= 3'd2	,		//写响应
				AXI_W_DONE		= 3'd3	;		//写操作完成

				
reg	[3:0]		s_axi_awaddr_r	= 4'h0;		//寄存器
reg	[31:0]		s_axi_wdata_r	= 32'h0;
reg				s_axi_awvalid_r	= 1'b0;
reg				s_axi_wvalid_r	= 1'b0;
reg				s_axi_bready_r	= 1'b0;


reg start_trans_flag;
always@(posedge	s_axi_aclk or negedge s_axi_aresetn)begin
	if(!s_axi_aresetn) begin
		start_trans_flag<=1'b0;
	end
	else if((AXI_W_STATE == AXI_W_DONE) && (trans_data_idx == 4'd15)) begin
		start_trans_flag<=1'b0;
	end
	else if(fre_valid)begin
		start_trans_flag<=1'b1;
	end
	else begin
		start_trans_flag <= start_trans_flag;
	end
end


always@(posedge	s_axi_aclk or negedge s_axi_aresetn)
begin
	if(!s_axi_aresetn)
	begin
		AXI_W_STATE		<= AXI_W_IDLE;
		s_axi_awvalid_r	<=1'b0;
		s_axi_awaddr_r	<=4'h0;
		s_axi_wvalid_r	<=1'b0;
		s_axi_wdata_r	<=32'h0;
		s_axi_bready_r	<=1'b0;

		trans_data_idx  <=4'h0;
	end
	else if(start_trans_flag)
	begin
		case(AXI_W_STATE)
			AXI_W_IDLE :begin
						s_axi_awvalid_r	<=1'b0;
						s_axi_awaddr_r	<=4'h0;
						s_axi_wvalid_r	<=1'b0;
						s_axi_wdata_r	<=32'h0;
						s_axi_bready_r	<=1'b0;
						AXI_W_STATE		<= AXI_W_ADD_DATA;
				end
			AXI_W_ADD_DATA:begin
						s_axi_awaddr_r  <= 4'h4;//没有配置中断了
						s_axi_awvalid_r <= 1'b1;

						s_axi_wdata_r   <= {24'h0,trans_data[trans_data_idx]};
						s_axi_wvalid_r	<= 1'b1;
						AXI_W_STATE		<= (s_axi_awready==1)?AXI_W_ACK:AXI_W_ADD_DATA;
				end	
			AXI_W_ACK	:begin
						s_axi_awaddr_r  <= 4'h0;
						s_axi_awvalid_r <= 1'b0;

						s_axi_wdata_r	<= 32'h0;
						s_axi_wvalid_r	<= 1'b0;

						s_axi_bready_r	<= (s_axi_bvalid==1)?1'b1:1'b0;
						AXI_W_STATE		<= (s_axi_bvalid==1)?AXI_W_DONE:AXI_W_ACK;
				end
			AXI_W_DONE	:begin
						s_axi_bready_r	<= 1'b0;
						trans_data_idx <= (trans_data_idx == 4'd15) ? 0 : trans_data_idx + 1; //当一个数据写完后idx才加，不能写在s_axi_wdata_r <= {24'h0,trans_data[trans_data_idx]};后面
						AXI_W_STATE		<= AXI_W_IDLE;						
				end
		endcase
	end
end

assign		s_axi_awvalid	= s_axi_awvalid_r;
assign		s_axi_awaddr	= s_axi_awaddr_r;
assign		s_axi_wvalid	= s_axi_wvalid_r;
assign		s_axi_wdata		= s_axi_wdata_r;
assign		s_axi_bready	= s_axi_bready_r;


/********************************************************
	UART
**********************************************************/

    
  axi_uartlite_0 u0_uart (
  .s_axi_aclk(s_axi_aclk),        // input wire s_axi_aclk           时钟信号
  .s_axi_aresetn(s_axi_aresetn),  // input wire s_axi_aresetn        复位信号
  .interrupt(interrupt),          // output wire interrupt

  .s_axi_awaddr(s_axi_awaddr),    // input wire [3 : 0] s_axi_awaddr 写地址
  .s_axi_awvalid(s_axi_awvalid),  // input wire s_axi_awvalid        写地址有效，主
  .s_axi_awready(s_axi_awready),  // output wire s_axi_awready       接收地址准备，从
  //写数据
  .s_axi_wdata(s_axi_wdata),      // input wire [31 : 0] s_axi_wdata 写数据，32位
  .s_axi_wstrb(4'b1111),          // input wire [3 : 0] s_axi_wstrb  写数据选择，指示更新的字节通道
  .s_axi_wvalid(s_axi_wvalid),    // input wire s_axi_wvalid         写数据有效，主
  .s_axi_wready(s_axi_wready),    // output wire s_axi_wready        接收数据准备，从
   //写应答
  .s_axi_bresp(s_axi_bresp),      // output wire [1 : 0] s_axi_bresp
  .s_axi_bvalid(s_axi_bvalid),    // output wire s_axi_bvalid        写入响应有效，从
  .s_axi_bready(s_axi_bready),    // input wire s_axi_bready         接收响应准备就绪，主
  //读地址
  .s_axi_araddr(s_axi_araddr),    // input wire [3 : 0] s_axi_araddr 读地址
  .s_axi_arvalid(s_axi_arvalid),  // input wire s_axi_arvalid        读地址有效，主
  .s_axi_arready(s_axi_arready),  // output wire s_axi_arready       读取地址就绪，从
  //读数据
  .s_axi_rdata(s_axi_rdata),      // output wire [31 : 0] s_axi_rdata读数据，32位
  .s_axi_rresp(s_axi_rresp),      // output wire [1 : 0] s_axi_rresp 读取响应;当读到地址和数据都会置0
  .s_axi_rvalid(s_axi_rvalid),    // output wire s_axi_rvalid        读数据有效，从
  .s_axi_rready(s_axi_rready),    // input wire s_axi_rready         读取数据就绪，主

  .rx(rx),                        // input wire rx
  .tx(tx)                         // output wire tx
);
 
    
    

endmodule


