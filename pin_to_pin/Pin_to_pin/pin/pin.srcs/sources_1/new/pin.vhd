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
		gen_clkin_period : real := 83.333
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

		-----------------------------------------------------------------------------------
		-- everything here may want to be completely internal signal wise for the end goal
		-----------------------------------------------------------------------------------
		-- deserializer
		port_valid_in_des : IN std_logic; -- counterpart of valid out, lets des know the current data is real (this seems unideal for single like data transmission and may need to be held high)
		port_data_out_des : OUT std_logic_vector(7 DOWNTO 0); -- output of des
		port_valid_out_des : OUT std_logic; --signals that data_out is complete, should be high before sampling ^^
		-- serializer
		--port_valid_in_ser : in std_logic:='1'; --ACTIVE LOW MUST SWAP IF DESIRED, signals to ser if data_in_ser is valid
		--port_data_in_ser : in std_logic_vector(7 downto 0); -- data in for the ser
		port_valid_out_ser : OUT std_logic; -- low when ser is idle, high when pushing the bit

		--port_ready_ser : out std_logic; -- ready signal to ser, ser will update to let you know its ready for the next input
		-- encoder / decoder chain (encoder fed by internal sequencer)
		port_dataout_enc : OUT std_logic_vector(9 DOWNTO 0); -- 10 bit output from the 8b encoder
		port_dataout_dec : OUT std_logic_vector(7 DOWNTO 0); -- 8 bit output from the 8b encoder
		port_ko : OUT std_logic; -- k flag indicator for decoder
		port_code_err : OUT std_logic; -- indicates if the 10 bits going into the decoder are invalid
		port_disp_err : OUT std_logic -- disparity flag
	);
END pin;

ARCHITECTURE arch OF pin IS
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

	-- encoder side
	SIGNAL sig_enc_ena : std_logic; --clock enable for encoder
	SIGNAL sig_enc_k : std_logic;-- k signal for encoder (switches between special and non special characters)
	SIGNAL sig_enc_datain : std_logic_vector(7 DOWNTO 0); --data into encoder
	SIGNAL sig_enc_dataout : std_logic_vector(9 DOWNTO 0); -- data out of encoder
	SIGNAL sig_enc_dataout_sister : std_logic_vector(9 DOWNTO 0) := (OTHERS => '0'); -- the sister so we can know when it changes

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
	signal sig_from_trigfalling, sig_from_trigfalling1, sig_from_trigfalling2 : std_logic;
	SIGNAL sig_from_len : std_logic_vector(const_addr_bits DOWNTO 0); --length of sending message
	SIGNAL sig_from_addr : std_logic_vector(const_addr_bits - 1 DOWNTO 0) := (OTHERS => '0'); -- drive this from 0 to whatever in order to shift the thing to get the data you need
	SIGNAL sig_from_data : std_logic_vector(7 DOWNTO 0); --encoded data based on sig from addr

	-- message TO the GUI (you received it)
	SIGNAL sig_to_trig : std_logic := '0'; -- trigger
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
		SIGNAL sig_data_in_des : std_logic_vector(9 DOWNTO 0); -- data in for the ser
	TYPE fsm_type_des IS (s0, s1, s2, s3, s4, s5, s6, s7, s8, s9, s10);
	SIGNAL fsm_des : fsm_type_des := s0;
	signal sig_descurrent: std_logic_vector(9 downto 0);
	
signal sig_descurrentcounter: unsigned(3 downto 0);
	
	
	--misc

	SIGNAL sig_idlestate_tx : std_logic := '1';
BEGIN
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

			port_dataout_enc <= sig_enc_dataout;

			inst_dec : ENTITY work.dec_8b10b
				PORT MAP(
					clk => sig_fastclk, reset => port_reset, 
					ena => sig_enc_ena, 
					datain => sig_enc_dataout, 
					ko => port_ko, dataout => port_dataout_dec, 
					code_err => port_code_err, disp_err => port_disp_err
				);

					---------------------------------------------------------------- ser / des
					inst_ser : ENTITY work.ser
						PORT MAP(
							clk => sig_fastclk, 
							reset => sig_reset_n, 
							valid_in => sig_valid_in_ser, 
							data_in => sig_data_in_ser, 
							valid_out => port_valid_out_ser, 
							data_out => port_data_out_ser, 
							ready => sig_ready_ser
						);
							port_tx <= '1'; -- placeholder (idle high), not wired yet

							inst_des : ENTITY work.deserializer
								PORT MAP(
									clk => sig_fastclk, reset => sig_reset_n, 
									valid_in => port_valid_in_des, data_in => port_data_in_des, 
									data_out => port_data_out_des, valid_out => port_valid_out_des
								);
									inst_gui : ENTITY work.gui_mailbox(arch_sim)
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
											port_to_gui_busy => sig_to_busy
										);
 
 
 
 
 
 

											PROCESS (sig_fastclk) BEGIN
											IF port_reset = '1' THEN
												NULL;
											ELSIF rising_edge(sig_fastclk) THEN
												IF sig_from_trigfalling = '1' THEN
 
													sig_idlestate_tx <= '0';
 
												END IF;
												if unsigned(sig_from_addr) = unsigned(sig_from_len) then
												
												sig_idlestate_tx<='1';
												
												end if;
												
											END IF;
END PROCESS;

-- serializer
PROCESS (sig_fastclk) BEGIN
IF port_reset = '1' THEN
	NULL;
ELSIF rising_edge(sig_fastclk) THEN

	CASE fsm_ser IS

		WHEN s0 => 

			IF sig_idlestate_tx = '1' THEN

				sig_enc_datain <= const_comma_k28_5;
				sig_enc_dataout_sister <= sig_enc_dataout;

				sig_enc_k <= '1';
				sig_from_addr<=(others=>'0');
				
			ELSE
				sig_enc_datain <= sig_from_data;
 

				sig_enc_k <= '0';

				


				
				
				sig_enc_dataout_sister <= sig_enc_dataout;

			END IF;

			sig_enc_ena <= '1';

			IF sig_enc_dataout_sister /= sig_enc_dataout THEN
				fsm_ser <= s1;
				
				if sig_idlestate_tx = '0' then
				sig_from_addr <= std_logic_vector(unsigned(sig_from_addr) + 1);
				end if;
			END IF;

		WHEN s1 => 

			sig_data_in_ser <= sig_enc_dataout;
			fsm_ser <= s2;

		WHEN s2 => 
			IF sig_ready_ser = '1' THEN
				sig_valid_in_ser <= '0';
				fsm_ser <= s3;

			END IF;

		WHEN s3 => 
			sig_enc_ena <= '0';

			sig_valid_in_ser <= '1';
			fsm_ser <= s0;
			
		WHEN OTHERS => 
			NULL;
	END CASE;
 
 
 
 
 
END IF;
END PROCESS;






---------------------------------
-- below is the deserializer logic
----------------------------------


process (sig_fastclk) begin
if port_reset = '1' then
null;
elsif rising_edge(sig_fastclk) then
case fsm_des is



when others=>null;
end case;






end if;



end process;



































--below is the demons

process (sig_fastclk)
begin
  if rising_edge(sig_fastclk) then
    if port_reset = '1' then
      sig_from_trigfalling1 <= '0';
      sig_from_trigfalling2 <= '0';
      sig_from_trigfalling <= '0';
    else
      sig_from_trigfalling1 <= sig_from_trig;   -- sync stage 1 (metastability)
      sig_from_trigfalling2  <= sig_from_trigfalling1;         -- sync stage 2 / "previous" value
      -- falling edge: was 1, now 0
      sig_from_trigfalling <= sig_from_trigfalling2 and (not sig_from_trigfalling1 );
    end if;
  end if;
end process;

end arch;