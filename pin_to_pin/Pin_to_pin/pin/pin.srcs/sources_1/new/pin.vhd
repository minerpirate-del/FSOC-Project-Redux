LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE ieee.numeric_std.ALL;

LIBRARY UNISIM;
USE UNISIM.VComponents.ALL;
ENTITY pin IS
	GENERIC (
		gen_clk_mult : real := 62.5;
		gen_clk_div : POSITIVE := 1;
		gen_out_div : real := 7.5;
		gen_clkin_period : real := 83.333;

		gen_clk_mult_rx : real := 62.5;
		gen_clk_div_rx : POSITIVE := 1;
		gen_out_div_rx : real := 3.75;
		gen_clkin_period_rx : real := 83.333
	);
	PORT (
		port_clk : IN std_logic; --clock pin
		port_reset : IN std_logic; -- active high reset

		-- serializer

		port_data_out_ser : OUT std_logic; -- ser output

		-- deserializer

		port_data_in_des : IN std_logic; -- des input

		port_rx : IN std_logic; -- rx from gui
		port_tx : OUT std_logic; -- tx from gui
		
		

port_led_locked    : OUT std_logic;   -- fast clk MMCM locked
port_led_locked_rx : OUT std_logic    -- rx clk MMCM locked

		-----------------------------------------------------------------------------------
		-- everything here may want to be completely internal signal wise for the end goal
		-----------------------------------------------------------------------------------
		-- deserializer
		--port_valid_in_des : IN std_logic; -- counterpart of valid out, lets des know the current data is real (this seems unideal for single like data transmission and may need to be held high)
		--port_data_out_des : OUT std_logic_vector(9 DOWNTO 0); -- output of des
		--port_valid_out_des : OUT std_logic; --signals that data_out is complete, should be high before sampling ^^
		-- serializer
		--port_valid_in_ser : in std_logic:='1'; --ACTIVE LOW MUST SWAP IF DESIRED, signals to ser if data_in_ser is valid
		--port_data_in_ser : in std_logic_vector(7 downto 0); -- data in for the ser
		--port_valid_out_ser : OUT std_logic; -- low when ser is idle, high when pushing the bit

		--port_ready_ser : out std_logic; -- ready signal to ser, ser will update to let you know its ready for the next input
		-- encoder / decoder chain (encoder fed by internal sequencer)
		--port_dataout_enc : OUT std_logic_vector(9 DOWNTO 0); -- 10 bit output from the 8b encoder
		--port_dataout_dec : OUT std_logic_vector(7 DOWNTO 0); -- 8 bit output from the 8b encoder
		--port_ko : OUT std_logic; -- k flag indicator for decoder
		--port_code_err : OUT std_logic; -- indicates if the 10 bits going into the decoder are invalid
		--port_disp_err : OUT std_logic -- disparity flag
	);
END pin;

ARCHITECTURE arch OF pin IS
--dump of stuff im not using

CONSTANT const_period_ns : real :=
    (gen_clkin_period * real(gen_clk_div) * gen_out_div) / gen_clk_mult;  -- one align_clk period, ns
    
    FUNCTION f_we_target (period_ns : real) RETURN integer IS
    VARIABLE v_cycles : integer;
BEGIN
    v_cycles := integer(125.0 / period_ns);      -- cycles needed for ~125 ns of we
    IF v_cycles < 2 THEN v_cycles := 2; END IF;  -- the counter structure gives at least 2 cycles
    IF v_cycles > 9 THEN v_cycles := 9; END IF;  -- must drop before the next character (10 cycles)
    RETURN v_cycles - 2;                         -- the structure adds 2 overhead cycles
END FUNCTION;

CONSTANT const_we_target : integer := f_we_target(const_period_ns);

    signal sig_valid_out_ser : std_logic; -- low when ser is idle, high when pushing the bit
    signal sig_dataout_enc : std_logic_vector(9 DOWNTO 0); -- 10 bit output from the 8b encoder
    signal sig_ko : std_logic; -- k flag indicator for decoder
    signal sig_code_err : std_logic; -- indicates if the 10 bits going into the decoder are invalid
    signal sig_disp_err : std_logic; -- disparity flag

	-- constants
	CONSTANT const_comma_k28_5 : std_logic_vector(7 DOWNTO 0) := x"BC";
	CONSTANT const_char_d : std_logic_vector(7 DOWNTO 0) := x"64";
	-- constant const_char_o : std_logic_vector(7 downto 0) := x"6F";
	-- constant const_char_g : std_logic_vector(7 downto 0) := x"67";

	-- clocking / reset
	SIGNAL sig_reset_n : std_logic; -- active low reset
	SIGNAL sig_fastclk : std_logic; --fast clk
	SIGNAL sig_locked : std_logic;-- goes high when fast clock is good
	SIGNAL sig_clkfb : std_logic; -- feedback
	SIGNAL sig_clkfb_bufg : std_logic;--buffer
	SIGNAL sig_mmcm_out : std_logic;-- raw clock dont use

	-- clocking / reset_rx
	SIGNAL sig_reset_n_rx : std_logic; -- active low reset
	SIGNAL sig_fastclk_rx : std_logic; --fast clk
	SIGNAL sig_locked_rx : std_logic;-- goes high when fast clock is good
	SIGNAL sig_clkfb_rx : std_logic; -- feedback
	SIGNAL sig_clkfb_bufg_rx : std_logic;--buffer
	SIGNAL sig_mmcm_out_rx : std_logic;-- raw clock dont use

	--alignmemnt clock
	SIGNAL sig_alignclock_early, sig_alignclock_early_meta : std_logic;
	SIGNAL sig_alignclockprev_early : std_logic;
	SIGNAL sig_alignclock_late, sig_alignclock_late_meta : std_logic;
	SIGNAL sig_alignclockprev_late : std_logic;

	SIGNAL sig_aligncounter : unsigned(1 DOWNTO 0) := (OTHERS => '0');
	SIGNAL sig_align_clk : std_logic;

	-- encoder side
	SIGNAL sig_enc_ena : std_logic; --clock enable for encoder
	SIGNAL sig_enc_k : std_logic;-- k signal for encoder (switches between special and non special characters)
	SIGNAL sig_enc_datain : std_logic_vector(7 DOWNTO 0); --data into encoder
	SIGNAL sig_enc_dataout : std_logic_vector(9 DOWNTO 0); -- data out of encoder
	SIGNAL sig_enc_dataout_sister : std_logic_vector(9 DOWNTO 0) := (OTHERS => '0'); -- the sister so we can know when it changes
 
 
	--decoder side
 
	SIGNAL sig_dec_datain : std_logic_vector(9 DOWNTO 0);

	-- sequencer state
	SIGNAL sig_seq_idx : INTEGER RANGE 0 TO 7 := 0;
	--gui type
	SIGNAL sig_dec_ena : std_logic;
	SIGNAL sig_dec_dataout : std_logic_vector(7 DOWNTO 0);
	SIGNAL sig_dec_ko : std_logic;
	SIGNAL sig_dec_code_err : std_logic;
	SIGNAL sig_dec_disp_err : std_logic;
	CONSTANT const_addr_bits : POSITIVE := 16; -- must match gen_addr_bits below

	-- message FROM the GUI (PC typed it)
	SIGNAL sig_from_trig : std_logic;
	SIGNAL sig_from_trigfalling, sig_from_trigfalling1, sig_from_trigfalling2 : std_logic;
	SIGNAL sig_from_len : std_logic_vector(const_addr_bits DOWNTO 0); --length of sending message
	SIGNAL sig_from_addr : std_logic_vector(const_addr_bits - 1 DOWNTO 0) := (OTHERS => '1'); -- drive this from 0 to whatever in order to shift the thing to get the data you need
	SIGNAL sig_from_data : std_logic_vector(7 DOWNTO 0); --encoded data based on sig from addr

	-- message TO the GUI (you received it)
	SIGNAL sig_to_trig : std_logic := '0'; -- trigger
 
	SIGNAL sig_idlestate_rxrising, sig_idlestate_rxrising1, sig_idlestate_rxrising2 : std_logic;
	SIGNAL sig_to_len : std_logic_vector(const_addr_bits DOWNTO 0) := (OTHERS => '0'); --length number
	SIGNAL sig_to_addr : std_logic_vector(const_addr_bits - 1 DOWNTO 0) := (OTHERS => '0'); -- box number
	SIGNAL sig_to_data : std_logic_vector(7 DOWNTO 0) := (OTHERS => '0'); --actual data
	SIGNAL sig_to_we : std_logic := '0'; -- write enable
	SIGNAL sig_to_busy : std_logic; -- dont write or trigger when high

	--serializer
	SIGNAL sig_data_in_ser : std_logic_vector(9 DOWNTO 0); -- data in for the ser
	TYPE fsm_type_ser IS (s0, s1, s2, s3, s4, s5, s6, s7, s8, s9, s10);
	SIGNAL fsm_ser : fsm_type_ser := s0;
	SIGNAL sig_valid_in_ser : std_logic := '1';--ACTIVE LOW MUST SWAP IF DESIRED, signals to ser if data_in_ser is valid
	SIGNAL sig_ready_ser : std_logic; -- ready signal to ser, ser will update to let you know its ready for the next input

	-- deserializer

	TYPE fsm_type_des IS (s0, s1, s2, s3, s4, s5, s6, s7, s8, s9, s10);
	SIGNAL fsm_des : fsm_type_des := s0;
	SIGNAL sig_current_des : std_logic_vector(9 DOWNTO 0);
	SIGNAL sig_valid_out_des : std_logic; --signals that data_out is complete, should be high before sampling ^^
	SIGNAL sig_data_out_des : std_logic_vector(9 DOWNTO 0); -- output of des

	--SIGNAL sig_current_descounter : unsigned(3 DOWNTO 0) := (OTHERS => '0');
 
 
	SIGNAL sig_valid_in_des : std_logic; -- counterpart of valid out, lets des know the current data is real (this seems unideal for single like data transmission and may need to be held high)
	SIGNAL sig_valid_in_descounter : unsigned(4 DOWNTO 0) := (OTHERS => '1');

	--misc
	signal sig_reset_n_des: std_logic:='1';
 
	SIGNAL port_data_in_des_simulation : std_logic; --must fix before generating bitstream

	SIGNAL sig_data_out_ser : std_logic;

	SIGNAL sig_idlestate_tx : std_logic := '1';
	SIGNAL sig_idlestate_rx : std_logic := '1';
	SIGNAL sig_comma_ind : std_logic;
	SIGNAL sig_from_gui_data_ind : std_logic_vector(0 DOWNTO 0) := "1";
	SIGNAL sig_from_gui_data_indsister : std_logic_vector(0 DOWNTO 0) := "1";
 
	SIGNAL sig_to_trigcounter : unsigned(4 DOWNTO 0) := (OTHERS => '1');
	
	signal sig_startingvalues : std_logic:='0';
	
	
	signal sig_to_wecounter : unsigned ( 4 downto 0):=(others=>'1');
	
	
	
SIGNAL sig_tx_seen : std_logic := '0';
SIGNAL sig_rx_seen : std_logic := '0';
BEGIN 
--port_led_locked    <= sig_locked;
--port_led_locked_rx <= sig_locked_rx;
port_led_locked    <= sig_tx_seen;   -- LD1: tx FSM left idle at least once
port_led_locked_rx <= sig_rx_seen;   -- LD2: rx FSM left idle at least once

	sig_reset_n <= NOT port_reset;

	---------------------------------------------------------------- clock
	inst_mmcm : MMCME2_BASE
		GENERIC MAP(
		CLKIN1_PERIOD => gen_clkin_period, 
		CLKFBOUT_MULT_F => gen_clk_mult, 
		DIVCLK_DIVIDE => gen_clk_div, 
		CLKOUT0_DIVIDE_F => gen_out_div)
		PORT MAP(
			CLKIN1 => port_clk, 
			CLKFBIN => sig_clkfb_bufg, 
			CLKFBOUT => sig_clkfb, 
			CLKOUT0 => sig_mmcm_out, 
			LOCKED => sig_locked, 
			PWRDWN => '0', 
			RST => port_reset
		);
			inst_bufg_fb : BUFG
			PORT MAP(I => sig_clkfb, O => sig_clkfb_bufg);
	inst_bufg_out : BUFG
	PORT MAP(I => sig_mmcm_out, O => sig_fastclk);
	inst_mmcm_rx : MMCME2_BASE
		GENERIC MAP(
		CLKIN1_PERIOD => gen_clkin_period_rx, 
		CLKFBOUT_MULT_F => gen_clk_mult_rx, 
		DIVCLK_DIVIDE => gen_clk_div_rx, 
		CLKOUT0_DIVIDE_F => gen_out_div_rx)
		PORT MAP(
			CLKIN1 => port_clk, 
			CLKFBIN => sig_clkfb_bufg_rx, 
			CLKFBOUT => sig_clkfb_rx, 
			CLKOUT0 => sig_mmcm_out_rx, 
			LOCKED => sig_locked_rx, 
			PWRDWN => '0', 
			RST => port_reset
		);

			inst_bufg_fb_Rx : BUFG
			PORT MAP(I => sig_clkfb_rx, O => sig_clkfb_bufg_rx);
inst_bufg_out_rx : BUFG
PORT MAP(I => sig_mmcm_out_rx, O => sig_fastclk_rx);

iddr_inst : IDDR
	GENERIC MAP(
	DDR_CLK_EDGE => "SAME_EDGE_PIPELINED", 
	INIT_Q1 => '0', 
	INIT_Q2 => '0', 
	SRTYPE => "SYNC"
	)
	PORT MAP(
		Q1 => sig_alignclock_early_meta, -- sampled on the rising edge
		Q2 => sig_alignclock_late_meta, -- sampled on the falling edge (half a cycle later)
		C => sig_fastclk_rx, 
		CE => '1', 
		D => port_data_in_des_simulation, 
		R => '0', 
		S => '0'
	);

		---------------------------------------------------------------- encoder -> decoder
		inst_enc : ENTITY work.enc_8b10b
			PORT MAP(
				clk => sig_fastclk, 
				reset => port_reset, 
				ena => sig_enc_ena, 
				KI => sig_enc_k, 
				datain => sig_enc_datain, 
				dataout => sig_enc_dataout
			);

				sig_dataout_enc <= sig_enc_dataout;

				inst_dec : ENTITY work.dec_8b10b
					PORT MAP(
						clk => sig_align_clk, reset => port_reset, 
						ena => sig_dec_ena, 
						datain => sig_dec_datain, 
						ko => sig_ko, 
						dataout => sig_dec_dataout, 
						code_err => sig_code_err, disp_err => sig_disp_err
					);

						---------------------------------------------------------------- ser / des
						inst_ser : ENTITY work.ser
							PORT MAP(
								clk => sig_fastclk, 
								reset => sig_reset_n, 
								valid_in => sig_valid_in_ser, 
								data_in => sig_data_in_ser, 
								valid_out => sig_valid_out_ser, 
								data_out => sig_data_out_ser, 
								ready => sig_ready_ser
							);
								--port_tx <= '1'; -- placeholder (idle high), not wired yet

								inst_des : ENTITY work.deserializer
									PORT MAP(
										clk => sig_align_clk, reset => sig_reset_n, 
										valid_in => sig_valid_in_des, data_in => port_data_in_des_simulation, 
										data_out => sig_data_out_des, valid_out => sig_valid_out_des,
										softreset=> sig_reset_n_des
										
									);
										inst_gui : ENTITY work.gui_mailbox(arch)
											-- inst_gui :ENTITY work.gui_mailbox(arch) -- hardware: the real UART version
												GENERIC MAP(gen_addr_bits => const_addr_bits)
											PORT MAP(
												port_clk => port_clk, 
												port_rx => port_rx, 
												port_tx => port_tx, 

												port_from_gui_trig => sig_from_trig, 
												port_from_gui_len => sig_from_len, 
												port_from_gui_addr => sig_from_addr, 
												port_from_gui_data => sig_from_data, 

												port_to_gui_trig => sig_to_trig, 
												port_to_gui_len => sig_to_len, 
												port_to_gui_addr => sig_to_addr, 
												port_to_gui_data => sig_to_data, 
												port_to_gui_we => sig_to_we, 
												port_to_gui_busy => sig_to_busy, 
												port_from_gui_data_ind => sig_from_gui_data_ind
											);
											
											
											
											
											
											
												port_data_out_ser <= sig_data_out_ser;
												
												
												
												
												
												
proc_dbg_tx : PROCESS (sig_fastclk, port_reset) BEGIN
  IF port_reset = '1' THEN
    sig_tx_seen <= '0';
  ELSIF rising_edge(sig_fastclk) THEN
    IF sig_idlestate_tx = '0' THEN sig_tx_seen <= '1'; END IF;
  END IF;
END PROCESS;

proc_dbg_rx : PROCESS (sig_fastclk_rx, port_reset) BEGIN
  IF port_reset = '1' THEN
    sig_rx_seen <= '0';
  ELSIF rising_edge(sig_fastclk_rx) THEN
    IF sig_idlestate_rx = '0' THEN sig_rx_seen <= '1'; END IF;
  END IF;
END PROCESS;

-- same again for rx on sig_align_clk, with sig_rx_state / idleStateRx / sig_rx_seen
												PROCESS (sig_fastclk) BEGIN
												IF port_reset = '1' THEN
													NULL;
												ELSIF rising_edge(sig_fastclk) THEN
													IF sig_from_trigfalling = '1' THEN

														sig_idlestate_tx <= '0';

													END IF;
													IF unsigned(sig_from_addr) = unsigned(sig_from_len) THEN

														sig_idlestate_tx <= '1';

													END IF;

												END IF;
END PROCESS;

-- serializer
PROCESS (sig_fastclk) BEGIN
IF port_reset = '1' THEN
	NULL;
ELSIF rising_edge(sig_fastclk) THEN

	CASE fsm_ser IS

		WHEN s0 => --feed encoder
 
			sig_valid_in_ser <= '0';

			IF sig_idlestate_tx = '1' THEN --if idlestate yes

				sig_enc_datain <= const_comma_k28_5;--feed encoder comma
				--sig_enc_dataout_sister <= sig_enc_dataout;

				sig_enc_k <= '1';--k flag special
				sig_from_addr <= (OTHERS => '0'); --set address to 0

			ELSE
				sig_enc_datain <= sig_from_data; --feed encoder whatever gui is showing
				sig_enc_k <= '0';-- non special character
				--sig_enc_dataout_sister <= sig_enc_dataout;

			END IF;
			fsm_ser <= s1;
			sig_enc_ena <= '1'; --encoder start encoding!
 
 
			--sig_data_in_ser <= sig_enc_dataout;
 
 
 
 
 

			-- IF sig_enc_dataout_sister /= sig_enc_dataout THEN
			-- --fsm_ser <= s2;
			-- 
			-- sig_enc_ena <= '0';

			-- IF sig_idlestate_tx = '0' THEN
			-- sig_from_addr <= std_logic_vector(unsigned(sig_from_addr) + 1);
			-- END IF;
			-- END IF;

		WHEN s1 => --take encoder and serialize and increment ram if needed
			fsm_ser <= s2;
			IF sig_idlestate_tx = '0' THEN
				--if (sig_from_gui_data_indsister/=sig_from_gui_data_ind)THEN
 
				sig_from_addr <= std_logic_vector(unsigned(sig_from_addr) + 1);
				--sig_from_gui_data_indsister<= not sig_from_gui_data_indsister;
 
 
				--END IF;
			ELSE
 
			END IF;
 
 
 
			-- case sig_valid_in_ser is
 
			-- when '1' =>
 
 
			-- sig_valid_in_ser <= '0';
 
			-- fsm_ser <= s0;
			-- when others=>
			-- null;
			-- end case;
 
			sig_enc_ena <= '0';
 
 
 
 
 

		WHEN s2 => fsm_ser <= s3;
 
 
 
 
 
 
		-- IF sig_ready_ser = '1' THEN
		-- sig_valid_in_ser <= '0';
 
		-- fsm_ser <= s0;

		-- END IF;

		WHEN s3 => 
 

 
			fsm_ser <= s4;
		WHEN s4 => fsm_ser <= s5;
		WHEN s5 => fsm_ser <= s6;
		WHEN s6 => fsm_ser <= s7;
		WHEN s7 => fsm_ser <= s8;
		WHEN s8 => 
			sig_data_in_ser <= sig_enc_dataout;
			sig_valid_in_ser <= '0';
			fsm_ser <= s9;
		WHEN s9 => fsm_ser <= s0;
		--WHEN s` => fsm_ser <= s0;
		sig_valid_in_ser <= '1';
		WHEN OTHERS => 
			NULL;
	END CASE;

END IF;
END PROCESS;
PROCESS (sig_fastclk_rx)BEGIN

IF rising_edge (sig_fastclk_rx) THEN
	sig_alignclock_late <= sig_alignclock_late_meta;
	sig_alignclock_early <= sig_alignclock_early_meta;

	sig_alignclockprev_late <= sig_alignclock_late;
	sig_alignclockprev_early <= sig_alignclock_early;
 
	IF sig_aligncounter = 3 THEN
 
		IF ((sig_alignclock_early /= sig_alignclockprev_late)) OR (sig_alignclock_early /= sig_alignclock_late) THEN

			--sig_aligncounter <= sig_aligncounter + 1;
 
 
 
		ELSE
 
			sig_aligncounter <= sig_aligncounter + 2;

 
		END IF;
 
	END IF;
 
	IF sig_aligncounter = 2 THEN
 
		IF ((sig_alignclock_early /= sig_alignclockprev_late)) OR (sig_alignclock_early /= sig_alignclock_late) THEN

			sig_aligncounter <= sig_aligncounter + 1;
 
 
 
		ELSE
 
			sig_aligncounter <= sig_aligncounter + 2;

 
		END IF;
 
	END IF;
 
	IF sig_aligncounter = 1 THEN
 
 
 
		sig_aligncounter <= sig_aligncounter + 2;

 
 
	END IF;
 
	IF sig_aligncounter = 0 THEN
 
		IF ((sig_alignclock_early /= sig_alignclockprev_late)) OR (sig_alignclock_early /= sig_alignclock_late) THEN

			sig_aligncounter <= sig_aligncounter + 1;
 
 
 
		ELSE
 
			sig_aligncounter <= sig_aligncounter + 2;

 
		END IF;
 
	END IF;
 
END IF;

END PROCESS;

PROCESS (sig_aligncounter)BEGIN
IF sig_aligncounter = 3 OR sig_aligncounter = 0 THEN --possibly need to do >1
	sig_align_clk <= '1';
ELSE

	sig_align_clk <= '0';

END IF;
END PROCESS;
---------------------------------
-- below is the deserializer logic
----------------------------------
--process (port_clk) begin
--if falling_edge (port_clk) and sig_to_trig = '1' then
--sig_to_trig<='0';
--end if;
--end process;
--port_data_in_des_simulation <= sig_data_out_ser;
port_data_in_des_simulation <= port_data_in_des;
PROCESS (sig_align_clk) BEGIN
IF port_reset = '1' THEN
	--sig_reset_n_des<='1';
ELSIF rising_edge(sig_align_clk) THEN
if sig_idlestate_rxrising = '1' then
sig_valid_in_des <= '0';
sig_startingvalues<='0';
sig_to_trig<='1';
sig_valid_in_descounter<=(others=>'1');
sig_reset_n_des<='0';

end if;

if sig_reset_n_des = '0' then
sig_reset_n_des<='1';

end if;
	

	IF sig_to_trig = '1' THEN
		IF sig_to_trigcounter = "11111" THEN
			sig_to_trigcounter <= (OTHERS => '0');
		ELSIF sig_to_trigcounter = integer((150.0 * gen_clk_mult) / (gen_clkin_period * real(gen_clk_div) * gen_out_div)) THEN
			sig_to_trigcounter <= (OTHERS => '1');
			sig_to_trig <= '0';
		ELSE
			sig_to_trigcounter <= sig_to_trigcounter + 1;
 

		END IF;
	END IF;
	sig_current_des (9) <= port_data_in_des_simulation;
	sig_current_des(8 DOWNTO 0) <= sig_current_des(9 DOWNTO 1);
	
	IF (sig_current_des = b"00111_11010" OR sig_current_des = b"11000_00101") THEN
			sig_startingvalues<='1';
			end if;
	
	if sig_startingvalues = '1' then
	
	IF fsm_des = s1 THEN

		IF (sig_current_des = b"00111_11010" OR 
		sig_current_des = b"11000_00101") or (sig_current_des = b"10000_01010" or sig_current_des=b"0111110101") or 
		(sig_current_des = b"01100_00010" or sig_current_des=b"10011_11101") THEN
		
			sig_idlestate_rx <= '1';
			--

			--sig_valid_in_des<='0';

		ELSE
		
			sig_idlestate_rx <= '0';

		END IF;
	END IF;
	
	end if;
	if sig_startingvalues = '1' then
	--if sig_valid_in_des /='1' then
	IF sig_current_des = b"00111_11010" OR sig_current_des = b"11000_00101" THEN
		sig_valid_in_descounter <= (OTHERS => '0');
		--sig_valid_in_des<='0';
		sig_comma_ind <= '1';
		--sig_idlestate_rx<='1';
	ELSE
		sig_comma_ind <= '0';
 
	END IF;
	IF sig_valid_in_descounter /= "11111" THEN
 
		IF sig_valid_in_descounter = 8 THEN
			sig_valid_in_des <= '1';
			sig_valid_in_descounter <= (OTHERS => '1');
		ELSif sig_idlestate_rxrising /= '1' then
			--sig_idlestate_rx<='1';
			sig_valid_in_descounter <= sig_valid_in_descounter + 1;
			--sig_valid_in_des<='0';
 
		END IF;
 
	END IF;
 end if;
 
	--end if;
 
 

END IF;
END PROCESS;

PROCESS (sig_align_clk) BEGIN

IF port_reset = '1' THEN
	NULL;
ELSIF falling_edge(sig_align_clk) THEN


if sig_idlestate_rxrising = '1' then 

	sig_to_addr <= (others=>'1');
	sig_to_len<= '0' & std_logic_vector(unsigned(sig_to_addr)+1);
	end if;

	-- IF sig_current_descounter = 9 THEN

	-- sig_current_descounter <= (OTHERS => '0');

	-- ELSE

	-- sig_current_descounter <= sig_current_descounter + 1;

	-- END IF;
	
	IF sig_to_we = '1' THEN
		IF sig_to_wecounter = "11111" THEN
			sig_to_wecounter <= (OTHERS => '0');
		ELSIF sig_to_wecounter = const_we_target THEN
			ELSIF sig_to_wecounter = integer((150.0 * gen_clk_mult) / (gen_clkin_period * real(gen_clk_div) * gen_out_div)) THEN
			sig_to_we <= '0';
		ELSE
			sig_to_wecounter <= sig_to_wecounter + 1;
 

		END IF;
	end if;
	
	CASE fsm_des IS

		WHEN s0 => 
			IF sig_valid_out_des = '1' THEN
 
				sig_dec_datain <= sig_data_out_des;
 
				--sig_dec_datain <= sig_data_out_des(0) & sig_data_out_des(1) &
				-- sig_data_out_des(2) & sig_data_out_des(3) &
				-- sig_data_out_des(4) & sig_data_out_des(5) &
				-- sig_data_out_des(6) & sig_data_out_des(7) &
				-- sig_data_out_des(8) & sig_data_out_des(9);
				fsm_des <= s1;
				sig_dec_ena <= '1';
				--sig_to_we <= '0';
 
			END IF;
		WHEN s1 => 
			sig_to_data <= sig_dec_dataout;
			
			if sig_idlestate_rx = '0' then
			sig_to_addr <= std_logic_vector(unsigned(sig_to_addr) + 1);
 end if;
			fsm_des <= s2;
			IF sig_idlestate_rx = '0' THEN
				sig_to_we <= '1';
 
			END IF;
 
			sig_dec_ena <= '0';
		WHEN s2 => fsm_des <= s3;
		WHEN s3 => fsm_des <= s4;
		WHEN s4 => fsm_des <= s5;
		WHEN s5 => fsm_des <= s6;
		WHEN s6 => fsm_des <= s7;
		WHEN s7 => fsm_des <= s8;
		WHEN s8 => fsm_des <= s9;
		WHEN s9 => fsm_des <= s0;
 
 
 
 
 
		WHEN OTHERS => NULL;
	END CASE;
END IF;

END PROCESS;

PROCESS (sig_align_clk)BEGIN
IF port_reset = '1' THEN

ELSIF falling_edge(sig_align_clk) THEN

END IF;

END PROCESS;

--below is the demons

PROCESS (sig_fastclk)
BEGIN
	IF rising_edge(sig_fastclk) THEN
		IF port_reset = '1' THEN
			sig_from_trigfalling1 <= '0';
			sig_from_trigfalling2 <= '0';
			sig_from_trigfalling <= '0';
		ELSE
			sig_from_trigfalling1 <= sig_from_trig; -- sync stage 1 (metastability)
			sig_from_trigfalling2 <= sig_from_trigfalling1; -- sync stage 2 / "previous" value
			-- falling edge: was 1, now 0
			sig_from_trigfalling <= sig_from_trigfalling2 AND (NOT sig_from_trigfalling1);
		END IF;
	END IF;
END PROCESS;

PROCESS (sig_align_clk)
BEGIN
	IF rising_edge(sig_align_clk) THEN
		IF port_reset = '1' THEN
			sig_idlestate_rxrising1 <= '0';
			sig_idlestate_rxrising2 <= '0';
			sig_idlestate_rxrising <= '0';
		ELSE
			sig_idlestate_rxrising1 <= sig_idlestate_rx; -- sync stage 1 (metastability)
			sig_idlestate_rxrising2 <= sig_idlestate_rxrising1; -- sync stage 2 / "previous" value
			-- rising edge: was 0, now 1
			sig_idlestate_rxrising <= (NOT sig_idlestate_rxrising2) AND sig_idlestate_rxrising1;
		END IF;
	END IF;
END PROCESS;
end arch;