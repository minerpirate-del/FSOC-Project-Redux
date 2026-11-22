library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

library UNISIM;
use UNISIM.VComponents.all;

entity pin is
  generic ( gen_clk_mult     : real     := 62.5;
            gen_clk_div      : positive := 1;
            gen_out_div      : real     := 7.5;
            gen_clkin_period : real     := 83.333 );
  port ( port_clk   : in std_logic; --clock pin
         port_reset : in std_logic; -- active high reset

 

         -- serializer
        
         port_data_out_ser  : out std_logic; -- ser output

         -- deserializer
         
         port_data_in_des : in std_logic; -- des input

         port_rx : in  std_logic; -- rx from gui
         port_tx : out std_logic;  -- tx from gui

  -----------------------------------------------------------------------------------
  -- everything here may want to be completely internal signal wise for the end goal
  ----------------------------------------------------------------------------------- 
  
  
        -- deserializer
        port_valid_in_des  : in  std_logic; -- counterpart of valid out, lets des know the current data is real (this seems unideal for single like data transmission and may need to be held high)
         port_data_out_des  : out std_logic_vector(7 downto 0); -- output of des
         port_valid_out_des : out std_logic; --signals that data_out is complete, should be high before sampling ^^
  
  
        -- serializer
         port_valid_in_ser  : in  std_logic; --ACTIVE LOW MUST SWAP IF DESIRED, signals to ser if data_in_ser is valid
         port_data_in_ser   : in  std_logic_vector(7 downto 0); -- data in for the ser
         port_valid_out_ser : out std_logic; -- low when ser is idle, high when pushing the bit
         
         port_ready_ser     : out std_logic; -- ready signal to ser, ser will update to let you know its ready for the next input
        
  
        -- encoder / decoder chain (encoder fed by internal sequencer)
         port_dataout_enc : out std_logic_vector(9 downto 0); -- 10 bit output from the 8b encoder
         port_dataout_dec : out std_logic_vector(7 downto 0); -- 8 bit output from the 8b encoder
         port_ko          : out std_logic; -- k flag indicator for decoder
         port_code_err    : out std_logic; -- indicates if the 10 bits going into the decoder are invalid
         port_disp_err    : out std_logic -- disparity flag
         
         
         );
end pin;

architecture arch of pin is


  -- constants
  constant const_comma_k28_5 : std_logic_vector(7 downto 0) := x"BC";
--  constant const_char_d      : std_logic_vector(7 downto 0) := x"64";
--  constant const_char_o      : std_logic_vector(7 downto 0) := x"6F";
--  constant const_char_g      : std_logic_vector(7 downto 0) := x"67";

  -- clocking / reset
  signal sig_reset_n    : std_logic; -- active low reset
  signal sig_fastclk    : std_logic; --fast clk 
  signal sig_locked     : std_logic;-- goes high when fast clock is good
  signal sig_clkfb      : std_logic; -- feedback
  signal sig_clkfb_bufg : std_logic;--buffer
  signal sig_mmcm_out   : std_logic;-- raw clock dont use

  -- encoder side
  signal sig_enc_ena     : std_logic; --clock enable for encoder
  signal sig_enc_k       : std_logic;-- k signal for encoder (switches between special and non special characters)
  signal sig_enc_datain  : std_logic_vector(7 downto 0); --data into encoder
  signal sig_enc_dataout : std_logic_vector(9 downto 0); -- data out of encoder 

  

  -- sequencer state
  signal sig_seq_idx : integer range 0 to 7 := 0;
  
  
  --gui type
  signal sig_dec_ena      : std_logic;
signal sig_dec_dataout  : std_logic_vector(7 downto 0);
signal sig_dec_ko       : std_logic;
signal sig_dec_code_err : std_logic;
signal sig_dec_disp_err : std_logic;


constant const_addr_bits : positive := 16;   -- must match gen_addr_bits below

-- message FROM the GUI (PC typed it)
signal sig_from_trig : std_logic; 
signal sig_from_len  : std_logic_vector(const_addr_bits downto 0); --length of sending message
signal sig_from_addr : std_logic_vector(const_addr_bits-1 downto 0) := (others => '0'); 
signal sig_from_data : std_logic_vector(7 downto 0);

-- message TO the GUI (you received it)
signal sig_to_trig   : std_logic := '0';
signal sig_to_len    : std_logic_vector(const_addr_bits downto 0)   := (others => '0');
signal sig_to_addr   : std_logic_vector(const_addr_bits-1 downto 0) := (others => '0');
signal sig_to_data   : std_logic_vector(7 downto 0)                 := (others => '0');
signal sig_to_we     : std_logic := '0';
signal sig_to_busy   : std_logic;





begin

  sig_reset_n <= not port_reset;

  ---------------------------------------------------------------- clock
  inst_mmcm : MMCME2_BASE
    generic map ( CLKIN1_PERIOD    => gen_clkin_period,
                  CLKFBOUT_MULT_F  => gen_clk_mult,
                  DIVCLK_DIVIDE    => gen_clk_div,
                  CLKOUT0_DIVIDE_F => gen_out_div )
    port map ( CLKIN1   => port_clk,
               CLKFBIN  => sig_clkfb_bufg,
               CLKFBOUT => sig_clkfb,
               CLKOUT0  => sig_mmcm_out,
               LOCKED   => sig_locked,
               PWRDWN   => '0',
               RST      => port_reset );

  inst_bufg_fb  : BUFG port map ( I => sig_clkfb,    O => sig_clkfb_bufg );
  inst_bufg_out : BUFG port map ( I => sig_mmcm_out, O => sig_fastclk );

  ---------------------------------------------------------------- encoder -> decoder
  inst_enc :  entity work.enc_8b10b
    port map ( clk => sig_fastclk, reset => port_reset,
               ena => sig_enc_ena, KI => sig_enc_k,
               datain => sig_enc_datain, dataout => sig_enc_dataout );

  port_dataout_enc <= sig_enc_dataout;

  inst_dec : entity work.dec_8b10b
    port map ( clk => sig_fastclk, reset => port_reset,
               ena => sig_enc_ena,
               datain => sig_enc_dataout,
               ko => port_ko, dataout => port_dataout_dec,
               code_err => port_code_err, disp_err => port_disp_err );

  ---------------------------------------------------------------- ser / des
  inst_ser : entity work.ser
    port map ( clk => sig_fastclk, reset => sig_reset_n,
               valid_in => port_valid_in_ser, data_in => port_data_in_ser,
               valid_out => port_valid_out_ser, data_out => port_data_out_ser,
               ready => port_ready_ser );

 
  port_tx           <= '1';   -- placeholder (idle high), not wired yet

  inst_des : entity work.deserializer
    port map ( clk => sig_fastclk, reset => sig_reset_n,
               valid_in => port_valid_in_des, data_in => port_data_in_des,
               data_out => port_data_out_des, valid_out => port_valid_out_des );

  ---------------------------------------------------------------- sequencer
  -- Idle = K28.5 comma. After 4 idle clocks, send "dog" once, then back to comma.
  inst_gui : entity work.gui_mailbox
  generic map ( gen_addr_bits => const_addr_bits )
  port map (
    port_clk           => port_clk,
    port_rx            => port_rx,
    port_tx            => port_tx,

    port_from_gui_trig => sig_from_trig,
    port_from_gui_len  => sig_from_len,
    port_from_gui_addr => sig_from_addr,
    port_from_gui_data => sig_from_data,

    port_to_gui_trig   => sig_to_trig,
    port_to_gui_len    => sig_to_len,
    port_to_gui_addr   => sig_to_addr,
    port_to_gui_data   => sig_to_data,
    port_to_gui_we     => sig_to_we,
    port_to_gui_busy   => sig_to_busy );
  

  
  
  
  


end arch;