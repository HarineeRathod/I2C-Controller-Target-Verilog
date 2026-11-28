//**********************************************************************************************************
//******************************************* I2C slave ******************************************************
//***********************************************************************************************************

//I2C SLAVE:
// defining the target module

module i2c_target(sda,scl,clk,rst,ack_error,done);
  
// defining the ports

input scl;
input clk,rst;
inout sda;
output reg ack_error;
output reg done;


// defining the parameters

localparam Idle=0;
localparam Read_addr=1;
localparam Ack1_send=2;
localparam Send_data=3;
localparam Controller_ack=4;
localparam Read_data=5;
localparam Ack2_send=6;
localparam Wait_pulse=7;
localparam Detect_stop=8;
  
reg [3:0] state=Idle;

//reg [7:0] mem [128];
reg [7:0] r_addr;
reg [6:0] addr;
//reg rd_mem=0;
//reg wr_mem=0;
  
reg [7:0] data_in;
reg [7:0] data_out;
reg sda_temp;
reg sda_enable;
reg [3:0] bitcnt=0;

// defining the parameter related to frequency

parameter ADDRS=7'b1101101;
initial
  begin
    $display("slave address is =%b",ADDRS);
    
  end
parameter system_freq=40000000;                                     //40 MHz
parameter i2c_freq=100000;                                               //standard mode frequency = 100 KHz
parameter clk_count_4bit=(system_freq/i2c_freq);             //clock count 400 cycle
parameter clk_count_1bit=(clk_count_4bit/4);                    //clk count 100 cycles
integer counter=0;
reg i2c_clk=0;

//4 pulses
reg [1:0] pulse=0;
reg bus_busy;

always@(posedge clk)
begin
	if(rst)                                 //reset condition
	begin
		pulse<=0;
		counter<=0;
	end 
	else if(~bus_busy)           //bus not busy, pulse starts , 00 to 99 period= pulse 0
	begin
		pulse<=2;
		counter<=202;   //synchronization
	end
	else if(counter == (clk_count_1bit-1))        //100 to 199 period= pulse 1
	begin
		pulse<=1;
		counter<=counter+1;
	end
	else if(counter == clk_count_1bit*2 - 1)        //200 to 299 period=pulse 2
	begin
		pulse<=2;
		counter<=counter+1;
	end
	else if(counter == clk_count_1bit*3 - 1)        //300 to 399 period=pulse 3
	begin
		pulse<=3;
		counter<=counter+1;
	end
	else if(counter == clk_count_1bit*4 - 1)        //at 400 , reset, period=pulse 0
	begin
		pulse<=0;
		counter<=0;
	end
	else
	begin
		counter<=counter + 1;
	end
end

reg scl_temp;
reg [2:0] NS=0;
reg match;


always@(posedge clk) begin
scl_temp<=scl;
end


reg r_ack;

  
  always@(posedge clk)
  begin 
  if(rst)
	begin
	 bitcnt<=0;
	 state<=Idle;
	 r_addr<=0;
	 sda_enable<=1;
	 sda_temp<=0;
	 addr<=0;
	 data_in<=0;
	 ack_error<=0;
	 done<=0;
	 bus_busy<=0;
	end
	
	else 
	begin
	
	case(state)
		Idle: begin
				if(scl==1 && sda==0)
					begin
					bus_busy<=1;
					state<=Wait_pulse;
					end
				else begin
					state<=Idle;
				end
			end
		Wait_pulse: begin 
				if(pulse==3 && counter==399) begin
					state<=Read_addr;
				end
				else state<=Wait_pulse;
			end
			
		Read_addr:begin
				
			sda_enable<=1;
			if(bitcnt<=7)  begin
					case(pulse)               //FSM for high to low pulse generation
						0: begin 
							end
						1: begin 
							end
						2: begin 
								 if(counter==200) begin
										 r_addr={r_addr[6:0],sda};
								 end
								 else begin
										 r_addr=r_addr;
								 end
							end
						3: begin 
							end
					endcase
						if(counter==clk_count_1bit*4 - 1)
								begin 
									state<= Read_addr;
									scl_temp<=0;
									bitcnt<=bitcnt+1;
								end
						else begin 
										state<= Read_addr;
						end	
				end
				
				else begin
					addr<=r_addr[7:1];
					//state<= Cmp_address;
                  $strobe("add is recived addr=%b",addr);
					state<=Ack1_send;
					bitcnt<=0;
					sda_enable<=1;
            end
				
		end//end of read add
      		
		Ack1_send: begin
          
					if(addr==ADDRS)
                      begin
						match=1'b1;
          //$display("ack is =%b",~match);
                      end
					else
                      begin
						match=1'b0;
                        //$display("ack is =%b",match);
                      end
		  
				case(pulse)  //FSM for high to low pulse generation
					0: begin 
						scl_temp<=0;
						sda_enable<=1;
						end
					1: begin 
					  sda_temp=~match;
					  sda_enable<=0;
					  $monitor("ack is =%b",~match);
						end
					2: begin
						end
					3: begin 
						end
				endcase
				if(counter==clk_count_1bit*4 - 1)
						begin 
							//state<= Read_addr;
							scl_temp<=0;
							bitcnt<=bitcnt+1;
							sda_enable<=1;
						end
						else
							begin 
								state<= Ack1_send;
							end	
				end
		Read_data:begin
			sda_enable<=1;
			if(bitcnt<=7)
			begin
				case(pulse)
				0:begin end
				1:begin end
                  2:begin data_in[7:0]<=(counter==200) ?{data_in[6:0],sda}: data_in ; end
				3:begin end
				endcase
 			
				if(counter==clk_count_1bit*4 - 1)
						begin 
							state<=Read_data;
							bitcnt<=bitcnt+1;
							
						end
						else
							begin 
								state<= Read_data;
							end	
				end
			else 
			begin
				state<=Ack2_send;
				bitcnt<=0;
				sda_enable<=0;
				//wr_mem<=1'b1;
			end
		end
		Ack2_send:begin
			case(pulse)
				0:begin sda_temp<=0; end
				1:begin end
				2:begin end
				3:begin end
			endcase
			if(counter==clk_count_1bit*4 - 1)
						begin 
							state<=Detect_stop;
							sda_enable<=1;
						end
			else
				begin 
					state<= Ack2_send;
				end	
		end
		Send_data:begin
			sda_enable<=0;
			if(bitcnt<=7)
			begin
				case(pulse)
				0:begin end
				1:begin sda_temp<= (counter==100) ? data_out[7-bitcnt] :sda_temp ;  end
				2:begin end
				3:begin end
				endcase
 			
				if(counter==clk_count_1bit*4 - 1)
						begin 
							state<=Send_data;
							bitcnt<=bitcnt+1;
							
						end
						else
							begin 
								state<= Send_data;
							end	
				end
			else 
			begin
				state<=Controller_ack;
				bitcnt<=0;
				sda_enable<=1;
			end
		end
	Controller_ack:begin
			case(pulse)
				0:begin end
				1:begin end
				2:begin r_ack<=(counter==200) ? sda : r_ack;  end
				3:begin end
			endcase
			if(counter==clk_count_1bit*4 - 1)
				begin
						if(r_ack==1)
						begin
							state<=Detect_stop;
							sda_enable<=1;
							ack_error=0;
						end
						else 
						begin
							ack_error<=1;
							state<=Detect_stop;
							sda_enable<=1;
						end
                end
			else
				begin 
					state<=Controller_ack;
				end	
		end
		
		Detect_stop: begin
          if(pulse==2'b11 && counter==399)
			begin
				state<=Idle;
				bus_busy<=0;
				done<=1;
			end
			else 
              begin
				state<=Detect_stop;
			end
		end
	default:state<=Idle;
	endcase
        end
    end
	 

assign sda=(sda_enable==0)?((sda_temp==0)?1'b0:1'b1):1'bz; 
endmodule
