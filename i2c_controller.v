//******************************************************************************************************
//********************************************Master *****************************************************
//********************************************************************************************************


module i2c_controller(clk,rst,new_data,addr,sda_in,scl_in,rw,data_in,data_out,bus_busy, ack_error,done);
input clk, rst;
input new_data; //flag for new data
input [6:0] addr; //7 bit address
input rw; //operation read & write
input [7:0] data_in; //8 bit data in 

inout sda_in; //serial data bidirectional port
inout scl_in; // searial clock line

output [7:0] data_out;
output reg bus_busy,ack_error,done; //flags for operations indication

//temporary value storage
reg scl_temp=0; 
reg sda_temp=0; 
reg [7:0] rx_data=0;
reg [7:0] tx_data=0;
//timing parameters
parameter system_freq=40000000;//40 MHz
parameter i2c_freq=100000;//standard mode frequency = 100 KHz
parameter clk_count_4bit=(system_freq/i2c_freq); //clock count 400 cycle
parameter clk_count_1bit=(clk_count_4bit/4);//clk count 100 cycles


// parameters to represent the states
localparam Idle=0;
localparam Start=1;
localparam Write_addr=2;//write address
localparam Ack_1=3;//from target for address
localparam Write_data=4;
localparam Read_data=5;
localparam Stop=6;
localparam Ack_2=7;//from target for data write
localparam Controller_ack=8;//from controller for data read


reg [3:0] state=Idle;


//reg i2c_clk=0;

//////pulse counting//////

reg [1:0]pulse;
integer counter=0;

always@(posedge clk) begin
	if(rst)                         //reset condition
	begin
		pulse<=0;
		counter<=0;
	end 
	else if(~bus_busy)        //bus not busy, pulse starts , 00 to 99 period= pulse 0
	begin
		pulse<=0;
		counter<=0;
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



/////////temporary registers used for FSM///////////	
reg [3:0] bitcounter=0; //for 8 bit serial data counting
reg [7:0] data_addr; // address data 
reg sda_enable=0;// enable serial data from target 
reg r_ack=0;//read acknowledgement
	
	always@(posedge clk)
	begin
      if(rst)   //reset all signal
		begin
			bitcounter<=0;
			data_addr<=0;
			scl_temp<=1;
			sda_temp<=1;
			state<=Idle;
			ack_error<=0;
			bus_busy<=0;
		    done<=0;
		end
	else 
		begin
			case(state)
			
		Idle:  //idle state 0
			begin
			
				done<=0;
				if(new_data==1)
				begin
					data_addr <= {addr,rw};
					tx_data<=data_in;
					bus_busy<=1;
					state<=Start;
					ack_error<=0;
				end
				else
				begin
					data_addr <= 0;
					bus_busy<=0;
					tx_data<=0;
					state<=Idle;
					ack_error<=0;
				end
			end
	
	
		Start:  //start state 1
			begin
				done<=0;
				sda_enable<=1;
				case(pulse)            //FSM for high to low pulse generation
				0: begin 
					scl_temp<=1;
					sda_temp<=1;
					end
				1: begin 
					scl_temp<=1;
					sda_temp<=1;
					end
				2: begin 
					scl_temp<=1;
					sda_temp<=0;
					end
				3: begin 
					scl_temp<=1;
					sda_temp<=0;
					end
				endcase
			
				if(counter==clk_count_1bit*4 - 1)
					begin 
					state<= Write_addr;
					scl_temp<=0;
					end
				else state<= Start;
			
			end
		Write_addr:   //address writing state
			begin
				sda_enable<=1;
				
				if(bitcounter<=7) begin
						case(pulse)            //FSM for high to low pulse generation
						0: begin 
							scl_temp<=0;
							sda_temp<=0;
							end
						1: begin 
							scl_temp<=0;
							sda_temp<=data_addr[7-bitcounter];  //send msb to lsb bit by bit
                        end
						2: begin 
							scl_temp<=1;
							end
						3: begin 
							scl_temp<=1;
							end
						endcase
				                
						if(counter==clk_count_1bit*4 - 1)
						begin 
							state<= Write_addr;
							scl_temp<=0;
							bitcounter<=bitcounter+1'b1;
						end
						else
							begin 
								state<= Write_addr;
							end
                  end
				else 
					begin
                      $display("add is sent addr=%b",data_addr[7:1]);
					state<=Ack_1;
					sda_enable<=0;
					bitcounter<=0;
					end
			end
			
		Ack_1: begin
				 sda_enable<=0;
			    case(pulse)
					0:begin
						scl_temp<=0;
						sda_temp<=0;
					end
					1: begin
						scl_temp<=0;
						sda_temp<=0;
					end
					2:begin
						scl_temp<=1;
						sda_temp<=0;
						r_ack<=sda_in;
                      $strobe("ack recieved =%b",r_ack);
					end
					3:begin
						scl_temp<=1;
					end
					endcase
				if(counter==clk_count_1bit*4 - 1)
				begin 
						if(r_ack==1'b0 && data_addr[0]==0)
							begin
								state<= Write_data;
								sda_temp<=0;
								sda_enable<=1;
								bitcounter<=0;
							end
						else if(r_ack==1'b0 && data_addr[0]==1)
							begin
								state<= Read_data;
								sda_temp<=1;
								sda_enable<=0;
								bitcounter<=0;
							end
						else 
							begin 
								state<= Stop;
								sda_enable<=1;
								ack_error<=1;
							end
				end
				else 
				begin
					state<=Ack_1;
				end
			end
		Write_data: begin
					if(bitcounter<=7) begin
						case(pulse)            //FSM for high to low pulse generation
						0: begin 
							scl_temp<=0;
							
							end
						1: begin 
							scl_temp<=0;
							sda_enable<=1;
							sda_temp<=tx_data[7-bitcounter];  //send msb to lsb bit by bit
                        end
						2: begin 
							scl_temp<=1;
							end
						3: begin 
							scl_temp<=1;
							end
						endcase
				                
						if(counter==clk_count_1bit*4 - 1)
						begin 
							state<= Write_data;
							scl_temp<=0;
							bitcounter<=bitcounter+1'b1;
						end
						else
							begin 
								state<= Write_data;
							end
                  end
				else 
					begin
                  //    $display("add is sent addr=%b",data_addr[7:1]);
					state<=Ack_2;
					sda_enable<=0;
					bitcounter<=0;
					end
			end
		Read_data: begin
				sda_enable=0;
					if(bitcounter<=7) begin
						case(pulse)            //FSM for high to low pulse generation
						0: begin 
							scl_temp<=0;
							sda_temp<=0;
							end
						1: begin 
							scl_temp<=0;
							sda_temp<=0; 
							//send msb to lsb bit by bit
                        end
						2: begin 
							scl_temp<=1;
                          rx_data[7:0]<=(counter==200)?{rx_data[6:0],sda_in} :rx_data;
							end
						3: begin 
							scl_temp<=1;
							end
						endcase
				                
						if(counter==clk_count_1bit*4 - 1)
						begin 
							state<= Read_data;
							scl_temp<=0;
							bitcounter<=bitcounter+1'b1;
						end
						else
							begin 
								state<= Read_data;
							end
                  end
				else 
					begin
                  //    $display("add is sent addr=%b",data_addr[7:1]);
					state<=Controller_ack;
					sda_enable<=1; //master sends acknowledgement to slave
					bitcounter<=0;
					end
			end
			
		Controller_ack: begin
			 sda_enable<=1;
			    case(pulse)
					0:begin
						scl_temp<=0;
						sda_temp<=1;
					end
					1: begin
						scl_temp<=0;
						sda_temp<=1;
					end
					2:begin
						scl_temp<=1;
						sda_temp<=1;
						
					end
					3:begin
						scl_temp<=1;
						sda_temp<=1;
					end
					endcase
				if(counter==clk_count_1bit*4 - 1)
				begin 
				state<= Stop;
				sda_temp<=0;
				sda_enable<=1;
				end
				else 
				begin
					state<=Controller_ack;
				end
		end
		Ack_2: begin
				 sda_enable<=0;
			    case(pulse)
					0:begin
						scl_temp<=0;
						sda_temp<=0;
					end
					1: begin
						scl_temp<=0;
						sda_temp<=0;
					end
					2:begin
						scl_temp<=1;
						sda_temp<=0;
						r_ack<=sda_in;
                    //  $strobe("ack recieved =%b",r_ack);
					end
					3:begin
						scl_temp<=1;
					end
					endcase
				if(counter==clk_count_1bit*4 - 1)
				begin 
				sda_temp<=0;
				sda_enable<=1;
						if(r_ack==1'b0)
							begin
								state<= Stop;
								ack_error<=0;
							end
						else 
							begin 
								state<= Stop;
								ack_error<=1;
							end
				end
				else 
				begin
					state<=Ack_2;
				end
			end
		Stop: begin
			sda_enable<=1;
			    case(pulse)
					0:begin
						scl_temp<=1;
						sda_temp<=0;
					end
					1: begin
						scl_temp<=1;
						sda_temp<=0;
					end
					2:begin
						scl_temp<=1;
						sda_temp<=1;
						
					end
					3:begin
						scl_temp<=1;
						sda_temp<=1;
					end
					endcase
				if(counter==clk_count_1bit*4 - 1)
				begin 
				scl_temp<=0;
				sda_enable<=1;
				state<=Idle;
				bus_busy<=0;
				done<=1;
				end
				else 
				begin
					state<=Stop;
				end
		end
		default: begin
				state<=Idle;
			end
						
		endcase
	end
    end
assign sda_in=(sda_enable==1)?((sda_temp==0)?1'b0:1'b1):1'bz;   //serial data output-bidirectional 
                                                                //here we have to use return value from slave
assign scl_in=scl_temp;
assign data_out=rx_data;
  
endmodule 
