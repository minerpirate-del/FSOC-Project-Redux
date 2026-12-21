LIBRARY IEEE;
USE IEEE.STD_LOGIC_1164.ALL;
USE ieee.numeric_std.ALL;

LIBRARY UNISIM;
USE UNISIM.VComponents.ALL;
ENTITY pin IS
	GENERIC (
		gen_clk_mult : real := 50.0;
		gen_clk_div : POSITIVE := 1;
		gen_out_div : real := 80.0;
		gen_clkin_period : real := 83.333;

		gen_clk_mult_rx : real := 50.0;
		gen_clk_div_rx : POSITIVE := 1;
		gen_out_div_rx : real := 80.0;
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
		port_dbg_later   : OUT std_logic;   -- DIP 7: flips on every "step later" request
        port_dbg_earlier : OUT std_logic;   -- DIP 40: flips on every "step earlier" request
		
		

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


SIGNAL sig_invert_rx : std_logic := '1';   -- '1' = invert rx data

	SIGNAL sig_rx_edge, sig_rx_data : std_logic := '0';
--dump of stuff im not using


	-- receiver watchdog: auto-reset if not locked for ~4-6 s
	SIGNAL sig_lock_bad   : std_logic := '0';                      -- set at each stats snapshot (rx clock)
	SIGNAL sig_wd_s1, sig_wd_s2, sig_wd_s3 : std_logic := '0';     -- sig_stats_tog synced to port_clk
	SIGNAL sig_wd_bad_cnt : integer RANGE 0 TO 3 := 0;             -- bad windows in a row
	SIGNAL sig_wd_idle    : integer RANGE 0 TO 60_000_000 := 0;    -- port_clk cycles since the last window (5 s max)
	SIGNAL sig_wd_hold    : integer RANGE 0 TO 12_000 := 0;        -- reset pulse length left (12,000 = 1 ms)
	SIGNAL sig_rst        : std_logic := '0';                      -- sig_rst OR watchdog

SIGNAL sig_err_run : integer RANGE 0 TO 3 := 0;   -- consecutive bad characters
SIGNAL sig_resync  : std_logic := '0';            -- 1-clock pulse: re-hunt for a comma


	-- link statistics (1-second windows, rx clock domain)
	CONSTANT const_rx_hz : integer :=
		integer(1.0e9 * gen_clk_mult_rx / (gen_clkin_period_rx * real(gen_clk_div_rx) * gen_out_div_rx)); -- rx clock in Hz (7.5 MHz now)
	SIGNAL sig_st_gate : integer RANGE 0 TO 2 * const_rx_hz := 0;
	SIGNAL sig_st_chars, sig_st_commas, sig_st_code,
	       sig_st_disp,  sig_st_msgs,   sig_st_steps : unsigned(23 DOWNTO 0) := (OTHERS => '0');
	SIGNAL sig_stats     : std_logic_vector(143 DOWNTO 0) := (OTHERS => '0');
	SIGNAL sig_stats_tog : std_logic := '0';
	SIGNAL sig_comma_prev, sig_later_prev, sig_earlier_prev : std_logic := '0';

    signal sig_comma_count: unsigned (26 downto 0):= (others=>'0');
    signal sig_comma_countcounter: unsigned (21 downto 0 ):= (others=>'0');
    signal sig_comma_display: std_logic_vector(26 downto 0):=(others=>'0');

SIGNAL sig_tx_sent_data : std_logic := '0';  -- '1' = s0 just encoded a byte from the mailbox

	-- rx phase tracking loop
	CONSTANT const_vote_limit     : integer := 4;      -- net early/late votes before asking to move (100 MHz build: 8)
	CONSTANT const_steps_per_vote : integer := 8;      -- MMCM fine steps (~30 ps each) per move   (100 MHz build: 1)
	CONSTANT const_ps_flip        : std_logic := '0';  -- set '1' if it locks onto garbage (direction backwards)
	SIGNAL sig_rx_data_prev : std_logic := '0';
	SIGNAL sig_vote         : integer RANGE -64 TO 64 := 0;
	SIGNAL sig_req_later_tog, sig_req_earlier_tog : std_logic := '0';      -- rx side, flips once per request
	SIGNAL sig_later_s1, sig_later_s2, sig_later_s3       : std_logic := '0';  -- synced to psclk
	SIGNAL sig_earlier_s1, sig_earlier_s2, sig_earlier_s3 : std_logic := '0';
	SIGNAL sig_ps_pending : integer RANGE -255 TO 255 := 0;  -- steps left to do (+ later, - earlier)
	SIGNAL sig_ps_en, sig_ps_incdec, sig_ps_busy : std_logic := '0';
	SIGNAL sig_ps_done : std_logic;
	SIGNAL sig_psclk_raw, sig_psclk : std_logic;            -- fixed 100 MHz for the phase stepper
	SIGNAL sig_locked_rx_s1, sig_locked_rx_s2 : std_logic := '0';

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
port_dbg_later   <= sig_req_later_tog;
port_dbg_earlier <= sig_req_earlier_tog;
--port_led_locked    <= sig_locked;
--port_led_locked_rx <= sig_locked_rx;
port_led_locked    <= sig_tx_seen;   -- LD1: tx FSM left idle at least once
port_led_locked_rx <= sig_rx_seen;   -- LD2: rx FSM left idle at least once

	sig_reset_n <= NOT sig_rst;

	---------------------------------------------------------------- clock
	inst_mmcm : MMCME2_BASE
		GENERIC MAP(
		CLKIN1_PERIOD => gen_clkin_period, 
		CLKFBOUT_MULT_F => gen_clk_mult, 
		DIVCLK_DIVIDE => gen_clk_div, 
				CLKOUT1_DIVIDE => 6,          -- 600 MHz VCO / 6 = 100 MHz psclk (redo if the VCO changes)
		
		CLKOUT0_DIVIDE_F => gen_out_div)
		PORT MAP(
			CLKIN1 => port_clk, 
			CLKFBIN => sig_clkfb_bufg, 
			CLKFBOUT => sig_clkfb, 
			CLKOUT0 => sig_mmcm_out, 
			LOCKED => sig_locked, 
			PWRDWN => '0', 
			CLKOUT1 => sig_psclk_raw,
			RST => sig_rst
		);
			inst_bufg_fb : BUFG
			PORT MAP(I => sig_clkfb, O => sig_clkfb_bufg);
	inst_bufg_out : BUFG
	PORT MAP(I => sig_mmcm_out, O => sig_fastclk);
		inst_bufg_psclk : BUFG
	PORT MAP(I => sig_psclk_raw, O => sig_psclk);
	inst_mmcm_rx : MMCME2_ADV
		GENERIC MAP(
		CLKIN1_PERIOD => gen_clkin_period_rx, 
		CLKFBOUT_MULT_F => gen_clk_mult_rx, 
		DIVCLK_DIVIDE => gen_clk_div_rx, 
				CLKOUT0_USE_FINE_PS => TRUE,
		CLKOUT0_DIVIDE_F => gen_out_div_rx)
		PORT MAP(
			CLKIN1 => port_clk, 
			CLKFBIN => sig_clkfb_bufg_rx, 
			CLKFBOUT => sig_clkfb_rx, 
			CLKOUT0 => sig_mmcm_out_rx, 
			LOCKED => sig_locked_rx, 
			PWRDWN => '0', 
						CLKIN2 => '0',
			CLKINSEL => '1',
			DADDR => (OTHERS => '0'),
			DI => (OTHERS => '0'),
			DWE => '0',
			DEN => '0',
			DCLK => '0',
			PSCLK => sig_psclk,
			PSEN => sig_ps_en,
			PSINCDEC => sig_ps_incdec,
			PSDONE => sig_ps_done,
			RST => sig_rst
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
		D => port_data_in_des, -- raw pin, no invert, 
		R => '0', 
		S => '0'
	);

		---------------------------------------------------------------- encoder -> decoder
		inst_enc : ENTITY work.enc_8b10b
			PORT MAP(
				clk => sig_fastclk, 
				reset => sig_rst, 
				ena => sig_enc_ena, 
				KI => sig_enc_k, 
				datain => sig_enc_datain, 
				dataout => sig_enc_dataout
			);

				sig_dataout_enc <= sig_enc_dataout;

				inst_dec : ENTITY work.dec_8b10b
					PORT MAP(
						clk => sig_align_clk, reset => sig_rst, 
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
														port_from_gui_data_ind => sig_from_gui_data_ind,   -- add the comma here
		port_stats             => sig_stats,
		port_stats_tog         => sig_stats_tog
											);
											
											
											
											
											
											
												port_data_out_ser <= sig_data_out_ser;
												
												
												
												
												
												
proc_dbg_tx : PROCESS (sig_fastclk, sig_rst) BEGIN
  IF sig_rst = '1' THEN
    sig_tx_seen <= '0';
  ELSIF rising_edge(sig_fastclk) THEN
    IF sig_idlestate_tx = '0' THEN sig_tx_seen <= '1'; END IF;
  END IF;
END PROCESS;

proc_dbg_rx : PROCESS (sig_fastclk_rx, sig_rst) BEGIN
  IF sig_rst = '1' THEN
    sig_rx_seen <= '0';
  ELSIF rising_edge(sig_fastclk_rx) THEN
    IF sig_idlestate_rx = '0' THEN sig_rx_seen <= '1'; END IF;
  END IF;
END PROCESS;

-- same again for rx on sig_align_clk, with sig_rx_state / idleStateRx / sig_rx_seen
												PROCESS (sig_fastclk) BEGIN
												IF sig_rst = '1' THEN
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
IF sig_rst = '1' THEN
	NULL;
ELSIF rising_edge(sig_fastclk) THEN

	CASE fsm_ser IS

		WHEN s0 => --feed encoder
 IF sig_idlestate_tx = '1' THEN
    sig_enc_datain <= const_comma_k28_5;
    sig_enc_k <= '1';
    sig_from_addr <= (OTHERS => '0');
    sig_tx_sent_data <= '0';
ELSE
    sig_enc_datain <= sig_from_data;
    IF sig_from_data = x"FD" THEN
        sig_enc_k <= '1';   -- AUTH goes out as K29.7
    ELSE
        sig_enc_k <= '0';
    END IF;
    sig_tx_sent_data <= '1';
END IF;

			sig_valid_in_ser <= '0';

--			IF sig_idlestate_tx = '1' THEN --if idlestate yes

--				sig_enc_datain <= const_comma_k28_5;--feed encoder comma
--				--sig_enc_dataout_sister <= sig_enc_dataout;

--				sig_enc_k <= '1';--k flag special
--				sig_from_addr <= (OTHERS => '0'); --set address to 0

--			ELSE
--    sig_enc_datain <= sig_from_data; --feed encoder whatever gui is showing
--    IF sig_from_data = x"FD" THEN
--        sig_enc_k <= '1';   -- AUTH goes out as K29.7
--    ELSE
--        sig_enc_k <= '0';   -- normal character
--    END IF;
--END IF;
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
--			IF sig_idlestate_tx = '0' THEN
--				--if (sig_from_gui_data_indsister/=sig_from_gui_data_ind)THEN
 
--				sig_from_addr <= std_logic_vector(unsigned(sig_from_addr) + 1);
--				--sig_from_gui_data_indsister<= not sig_from_gui_data_indsister;
 
 
--				--END IF;
--			ELSE
 
--			END IF;
		
    IF sig_tx_sent_data = '1' THEN
        sig_from_addr <= std_logic_vector(unsigned(sig_from_addr) + 1);
    END IF;
    sig_enc_ena <= '0';
 
 
 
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

--PROCESS (sig_aligncounter)BEGIN
--IF sig_aligncounter = 3 OR sig_aligncounter = 0 THEN --possibly need to do >1
--	sig_align_clk <= '1';
--ELSE

--	sig_align_clk <= '0';

--END IF;
--END PROCESS;
sig_align_clk <= sig_fastclk_rx;   -- the MMCM output is the aligned clock now


---------------------------------
-- below is the deserializer logic
----------------------------------
--process (port_clk) begin
--if falling_edge (port_clk) and sig_to_trig = '1' then
--sig_to_trig<='0';
--end if;
--end process;
--port_data_in_des_simulation <= sig_data_out_ser;


port_data_in_des_simulation <= sig_rx_data xor sig_invert_rx;


PROCESS (sig_align_clk) BEGIN
IF sig_rst = '1' THEN
	--sig_reset_n_des<='1';
ELSIF rising_edge(sig_align_clk) THEN
if sig_resync = '1' then                 -- re-align only when actually misaligned
	sig_valid_in_des        <= '0';
	sig_startingvalues      <= '0';
	sig_valid_in_descounter <= (others => '1');
	sig_reset_n_des         <= '0';
end if;
if sig_idlestate_rxrising = '1' then      -- end of a message: just hand it to the mailbox
	sig_to_trig <= '1';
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

IF sig_rst = '1' THEN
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
		--ELSIF sig_to_wecounter = const_we_target THEN
		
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
			IF sig_idlestate_rx = '0' THEN
				sig_to_addr <= std_logic_vector(unsigned(sig_to_addr) + 1);
			END IF;
			sig_dec_ena <= '0';
			fsm_des <= s2;
		WHEN s2 =>
			-- one clock after data/address: both are stable whenever the mailbox samples we
			IF sig_idlestate_rx = '0' THEN
				sig_to_we <= '1';
			END IF;
			fsm_des <= s3;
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
IF sig_rst = '1' THEN

ELSIF falling_edge(sig_align_clk) THEN

END IF;

END PROCESS;

--below is the demons


process (sig_align_clk) begin
if sig_rst = '0' then
elsif falling_edge(sig_align_clk) then
if sig_comma_ind ='1' then

sig_comma_count<=sig_comma_count+1;

end if;


if sig_comma_countcounter = (1200000 - 1) then

sig_comma_display <= std_logic_vector(sig_comma_count);
sig_comma_countcounter<=(others=>'0');
sig_comma_count<=(others=>'0');
else 

sig_comma_countcounter<=sig_comma_countcounter+1;


end if;




end if;
end process;


-- early/late detector + vote counter (rx clock domain)
-- per clock: previous mid-bit sample, then the edge sample, then this mid-bit sample
proc_phase_detect : PROCESS (sig_fastclk_rx) BEGIN
	IF rising_edge(sig_fastclk_rx) THEN
		sig_rx_data_prev <= sig_rx_data;
		IF sig_rx_data_prev /= sig_rx_data THEN            -- the data changed, so the edge sample sat on a transition
			IF sig_rx_edge = sig_rx_data_prev THEN         -- it still saw the old bit: clock is EARLY
				IF sig_vote >= const_vote_limit - 1 THEN
					sig_vote <= 0;
					sig_req_later_tog <= NOT sig_req_later_tog;
				ELSE
					sig_vote <= sig_vote + 1;
				END IF;
			ELSE                                           -- it already saw the new bit: clock is LATE
				IF sig_vote <= 1 - const_vote_limit THEN
					sig_vote <= 0;
					sig_req_earlier_tog <= NOT sig_req_earlier_tog;
				ELSE
					sig_vote <= sig_vote - 1;
				END IF;
			END IF;
		END IF;
	END IF;
END PROCESS;

-- catch the requests on psclk and walk the MMCM phase (one step = 1/56 VCO period)
proc_phase_step : PROCESS (sig_psclk)
	VARIABLE v_pend : integer RANGE -255 TO 255;
BEGIN
	IF rising_edge(sig_psclk) THEN
		sig_locked_rx_s1 <= sig_locked_rx;       sig_locked_rx_s2 <= sig_locked_rx_s1;
		sig_later_s1   <= sig_req_later_tog;     sig_later_s2   <= sig_later_s1;   sig_later_s3   <= sig_later_s2;
		sig_earlier_s1 <= sig_req_earlier_tog;   sig_earlier_s2 <= sig_earlier_s1; sig_earlier_s3 <= sig_earlier_s2;
		sig_ps_en <= '0';
		IF sig_rst = '1' OR sig_locked_rx_s2 = '0' THEN
			sig_ps_pending <= 0;
			sig_ps_busy    <= '0';
		ELSE
			v_pend := sig_ps_pending;
			IF (sig_later_s2 XOR sig_later_s3) = '1' AND v_pend < 64 THEN
				v_pend := v_pend + const_steps_per_vote;
			END IF;
			IF (sig_earlier_s2 XOR sig_earlier_s3) = '1' AND v_pend > -64 THEN
				v_pend := v_pend - const_steps_per_vote;
			END IF;
			IF sig_ps_busy = '1' THEN
				IF sig_ps_done = '1' THEN sig_ps_busy <= '0'; END IF;
			ELSIF v_pend > 0 THEN
				sig_ps_incdec <= NOT const_ps_flip;   -- move later
				sig_ps_en <= '1'; sig_ps_busy <= '1';
				v_pend := v_pend - 1;
			ELSIF v_pend < 0 THEN
				sig_ps_incdec <= const_ps_flip;       -- move earlier
				sig_ps_en <= '1'; sig_ps_busy <= '1';
				v_pend := v_pend + 1;
			END IF;
			sig_ps_pending <= v_pend;
		END IF;
	END IF;
END PROCESS;


-- 1x rx clock: rising-edge sample sits on the bit boundary, falling-edge sample is mid-bit
proc_rx_sample : PROCESS (sig_fastclk_rx) BEGIN
	IF rising_edge(sig_fastclk_rx) THEN
		sig_rx_edge <= sig_alignclock_early_meta;   -- IDDR Q1, rising edge  (used in step 2)
		sig_rx_data <= sig_alignclock_late_meta;    -- IDDR Q2, falling edge (the data)
	END IF;
END PROCESS;

PROCESS (sig_fastclk)
BEGIN
	IF rising_edge(sig_fastclk) THEN
		IF sig_rst = '1' THEN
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
		IF sig_rst = '1' THEN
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


-- link statistics: count for 1 s, then snapshot all six and flip sig_stats_tog
proc_stats : PROCESS (sig_align_clk) BEGIN
	IF rising_edge(sig_align_clk) THEN
		sig_comma_prev   <= sig_comma_ind;
		sig_later_prev   <= sig_req_later_tog;
		sig_earlier_prev <= sig_req_earlier_tog;

		IF sig_st_gate = 2* const_rx_hz - 1 THEN
			sig_st_gate   <= 0;
			sig_stats     <= std_logic_vector(sig_st_chars) & std_logic_vector(sig_st_commas) &
			                 std_logic_vector(sig_st_code)  & std_logic_vector(sig_st_disp)   &
			                 std_logic_vector(sig_st_msgs)  & std_logic_vector(sig_st_steps);
			sig_stats_tog <= NOT sig_stats_tog;
						-- lock verdict for this window: nothing decoded, or more than 1 in 4 characters bad
			IF sig_st_chars = 0 OR sig_st_code > shift_right(sig_st_chars, 2)
   OR sig_st_disp > shift_right(sig_st_chars, 2) THEN
				sig_lock_bad <= '1';
			ELSE
				sig_lock_bad <= '0';
			END IF;
			sig_st_chars  <= (OTHERS => '0');
			sig_st_commas <= (OTHERS => '0');
			sig_st_code   <= (OTHERS => '0');
			sig_st_disp   <= (OTHERS => '0');
			sig_st_msgs   <= (OTHERS => '0');
			sig_st_steps  <= (OTHERS => '0');
		ELSE
			sig_st_gate <= sig_st_gate + 1;

			-- one decoded character per s2 (decoder outputs settled one clock earlier)
			IF fsm_des = s2 THEN
				sig_st_chars <= sig_st_chars + 1;
				IF sig_code_err = '1' THEN sig_st_code <= sig_st_code + 1; END IF;
				IF sig_disp_err = '1' THEN sig_st_disp <= sig_st_disp + 1; END IF;
			END IF;

			-- rising edge of comma_ind (so a stuck '1' is not counted every clock)
			IF sig_comma_ind = '1' AND sig_comma_prev = '0' THEN
				sig_st_commas <= sig_st_commas + 1;
			END IF;

			-- end of a received message (real or junk)
			IF sig_idlestate_rxrising = '1' THEN
				sig_st_msgs <= sig_st_msgs + 1;
			END IF;

			-- phase loop asked to move (either direction)
			IF (sig_req_later_tog XOR sig_later_prev) = '1' OR
			   (sig_req_earlier_tog XOR sig_earlier_prev) = '1' THEN
				sig_st_steps <= sig_st_steps + 1;
			END IF;
		END IF;
	END IF;
END PROCESS;
proc_resync : PROCESS (sig_align_clk) BEGIN
	IF rising_edge(sig_align_clk) THEN
		sig_resync <= '0';
		IF fsm_des = s2 THEN
			IF sig_code_err = '1' OR sig_disp_err = '1' THEN
				IF sig_err_run = 3 THEN          -- 4 bad characters in a row: misaligned
					sig_err_run <= 0;
					sig_resync  <= '1';
				ELSE
					sig_err_run <= sig_err_run + 1;
				END IF;
			ELSE
				sig_err_run <= 0;
			END IF;
		END IF;
	END IF;
END PROCESS;

-- watchdog on the raw 12 MHz clock (keeps running while the MMCMs are in reset)
proc_watchdog : PROCESS (port_clk) BEGIN
	IF rising_edge(port_clk) THEN
		sig_wd_s1 <= sig_stats_tog;
		sig_wd_s2 <= sig_wd_s1;
		sig_wd_s3 <= sig_wd_s2;

		IF sig_wd_hold /= 0 THEN
			-- holding everything in reset
			sig_wd_hold    <= sig_wd_hold - 1;
			sig_wd_idle    <= 0;
			sig_wd_bad_cnt <= 0;
		ELSIF sig_wd_s2 /= sig_wd_s3 THEN
			-- a stats window just finished; sig_lock_bad has been stable since it was set
			sig_wd_idle <= 0;
			IF sig_lock_bad = '1' THEN
				IF sig_wd_bad_cnt = 1 THEN          -- second bad window in a row: reset
					sig_wd_bad_cnt <= 0;
					sig_wd_hold    <= 12_000;
				ELSE
					sig_wd_bad_cnt <= sig_wd_bad_cnt + 1;
				END IF;
			ELSE
				sig_wd_bad_cnt <= 0;
			END IF;
		ELSIF sig_wd_idle = 60_000_000 - 1 THEN
			-- no window finished for 5 s: the rx clock is not running, reset
			sig_wd_idle <= 0;
			sig_wd_hold <= 12_000;
		ELSE
			sig_wd_idle <= sig_wd_idle + 1;
		END IF;
	END IF;
END PROCESS;

sig_rst <= '1' WHEN port_reset = '1' OR sig_wd_hold /= 0 ELSE '0';

end arch;