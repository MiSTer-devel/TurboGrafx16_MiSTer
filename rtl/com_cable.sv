// com_cable.sv
//
// COM Cable: the link cable of the PC Engine GT / TurboExpress
//
// On the GT the joypad chip (BU5782K) also drives the COM connector, straight from the two
// joypad output bits of the HuC6280:
//
//    SEL = $1000 bit 0
//    CLR = $1000 bit 1
//
// Each one is an open drain line shared by both consoles. Writing 0 pulls the line low,
// writing 1 lets go of it, and it only goes high once both consoles have let go. While a
// console has its own CLR bit at 1, the pad is off the port and the console reads the lines
// instead, its own pull included:
//
//    D0 = CLR line
//    D1 = SEL line
//    D2 = D3 = 0
//
// So the cable is wired straight through: SEL to SEL, CLR to CLR, GND to GND.
//
// CLR hold:
//    A console lets go of CLR to show that it is listening, and the sender starts as soon as
//    it sees that. Two things can go wrong. Every pad scan lets go of CLR as well, for about
//    1us, and a sender that looks right then talks to nobody. And Puzzle Boy's sender can be
//    so quick that it pulls the lines before the listener has looked at them.
//    The slow rise of the lines hides some of this on real hardware. Here CLR is kept low for
//    HOLD clocks after the game lets go of it, and a high from the other console has to last
//    for HOLD clocks before it counts. A real GT on the other end can do neither, so both are
//    needed to cover both directions.
//    Both only apply once CLR has been low for LONG clocks, as it is between transfers. Data
//    bits have no time to spare. Falcon sends them over CLR, 7us each, so 8 zeros in a row
//    keep it low for 57us at most. The other games send them over SEL, which is never delayed.
//

module COM_CABLE
#(
	parameter HOLD = 95,            // 2.2us at 42.95MHz (127 at most)
	parameter LONG = 2750           // 64us at 42.95MHz (4095 at most)
)
(
	input         clk_sys,          // system clock
	input         i_Enable,         // low = cable unplugged: lines released, pad always on the port

	input   [1:0] i_Joy,            // Joypad port outputs {CLR, SEL}

	output        o_Active,         // high if the lines are on the port instead of the pad
	output  [3:0] o_Data,

	// USER I/O side, open drain: 0 = pull low, 1 = release
	output reg    o_Sel = 1,
	output reg    o_Clr = 1,
	input         i_Sel,
	input         i_Clr
);

wire sel = i_Joy[0] | ~i_Enable;
wire clr = i_Joy[1] | ~i_Enable;

reg  [7:0] clr_age = '1;           // clocks since the game let go of CLR
reg [11:0] out_low = 0;            // clocks we have been pulling CLR low, up to LONG
wire       out_long = (out_low == LONG);

always @(posedge clk_sys) begin
	if (!clr) clr_age <= 0;
	else if (!(&clr_age)) clr_age <= clr_age + 1'd1;

	if (o_Clr) out_low <= 0;
	else if (!out_long) out_low <= out_low + 1'd1;

	o_Sel <= sel;
	o_Clr <= clr && (!out_long || clr_age >= HOLD);
end

reg  [3:0] sel_sr = '1, clr_sr = '1; // [1:0] synchronizer, [3:1] last three samples
reg        sel_line = 1, clr_line = 1;
reg  [7:0] clr_cnt = 0;
reg [11:0] in_low = 0;             // clocks the CLR line has been low, up to LONG
wire       in_long = (in_low == LONG);

// CLR going high this soon after our own release is our own edge. It has been held already.
wire       clr_own = (clr_age < 2*HOLD);
wire [7:0] clr_need = (in_long && !clr_own) ? 8'(HOLD) : 8'd2;

always @(posedge clk_sys) begin
	sel_sr <= {sel_sr[2:0], i_Sel};
	clr_sr <= {clr_sr[2:0], i_Clr};

	// three equal samples in a row, so a short spike does not count
	if (&sel_sr[3:1]) sel_line <= 1;
	if (~|sel_sr[3:1]) sel_line <= 0;

	if (~|clr_sr[3:1]) begin
		clr_line <= 0;
		clr_cnt  <= 0;
	end
	else if (clr_sr[1]) begin
		if (clr_cnt >= clr_need) clr_line <= 1;
		else clr_cnt <= clr_cnt + 1'd1;
	end

	if (clr_line) in_low <= 0;
	else if (!in_long) in_low <= in_low + 1'd1;
end

assign o_Active = i_Enable & i_Joy[1];
assign o_Data   = {2'b00, sel_line, clr_line};

endmodule
