library IEEE;
use IEEE.Std_logic_1164.all;

entity pin_tb is
end;

architecture bench of pin_tb is

  component pin
    generic ( gen_clk_mult     : real     := 62.5; -- 2000-64000 step 0.125
              gen_clk_div      : positive := 1; -- 1-106 step 1
              gen_out_div      : real     := 7.5;-- 128 step 0.125
              gen_clkin_period : real     := 83.333 ); -- signaling clock period
    port ( port_clk   : in std_logic; --clock pin
           port_reset : in std_logic; -- active high reset
           port_dataout_enc : out std_logic_vector(9 downto 0); -- 10 bit output from the 8b encoder
           port_dataout_dec : out std_logic_vector(7 downto 0); -- 8 bit output from the 8b encoder
           port_ko          : out std_logic; -- k flag indicator for decoder
           port_code_err    : out std_logic; -- indicates if the 10 bits going into the decoder are invalid
           port_disp_err    : out std_logic; -- disparity flag
           port_valid_in_ser  : in  std_logic; --ACTIVE LOW MUST SWAP IF DESIRED, signals to ser if data_in_ser is valid
           port_data_in_ser   : in  std_logic_vector(7 downto 0); -- data in for the ser
           port_valid_out_ser : out std_logic; -- low when ser is idle, high when pushing the bit
           
           port_ready_ser     : out std_logic; -- ready signal to ser, ser will update to let you know its ready for the next input
           port_valid_in_des  : in  std_logic; -- counterpart of valid out, lets des know the current data is real (this seems unideal for single like data transmission and may need to be held high)
           port_data_out_des  : out std_logic_vector(7 downto 0); -- output of des
           port_valid_out_des : out std_logic; --signals that data_out is complete, should be high before sampling ^^
           
           
           
           port_data_in_des : in std_logic; -- des input
           port_data_out_ser  : out std_logic; -- ser output
           port_rx : in  std_logic; -- rx from gui
           port_tx : out std_logic ); -- tx from gui
           
  -----------------------------------------------------------------------------------
  -- everything here may want to be completely internal signal wise for the end goal
  -----------------------------------------------------------------------------------
  end component;

  signal sig_clk   : std_logic := '0';
  signal sig_reset : std_logic := '1';
  signal sig_dataout_enc : std_logic_vector(9 downto 0);
  signal sig_dataout_dec : std_logic_vector(7 downto 0);
  signal sig_ko          : std_logic;
  signal sig_code_err    : std_logic;
  signal sig_disp_err    : std_logic;
  signal sig_valid_in_ser  : std_logic := '0';
  signal sig_data_in_ser   : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_valid_out_ser : std_logic;
  signal sig_data_out_ser  : std_logic;
  signal sig_ready_ser     : std_logic;
  signal sig_valid_in_des  : std_logic := '0';
  signal sig_data_out_des  : std_logic_vector(7 downto 0);
  signal sig_valid_out_des : std_logic;
  signal sig_data_in_des : std_logic;
  signal sig_rx : std_logic := '1';
  signal sig_tx : std_logic;

begin

  -- simulation-only generics: 8 ns in, x8 /1 => 1 GHz VCO, 1 ns fastclk
  inst_uut : pin
    generic map ( gen_clk_mult     => 8.0,
                  gen_clk_div      => 1,
                  gen_out_div      => 1.0,
                  gen_clkin_period => 8.0 )
    port map ( port_clk            => sig_clk,
               port_reset          => sig_reset,
               port_dataout_enc    => sig_dataout_enc,
               port_dataout_dec    => sig_dataout_dec,
               port_ko             => sig_ko,
               port_code_err       => sig_code_err,
               port_disp_err       => sig_disp_err,
               port_valid_in_ser   => sig_valid_in_ser,
               port_data_in_ser    => sig_data_in_ser,
               port_valid_out_ser  => sig_valid_out_ser,
               port_data_out_ser   => sig_data_out_ser,
               port_ready_ser      => sig_ready_ser,
               port_valid_in_des   => sig_valid_in_des,
               port_data_out_des   => sig_data_out_des,
               port_valid_out_des  => sig_valid_out_des,
               port_data_in_des    => sig_data_in_des,
               
               port_rx             => sig_rx,
               port_tx             => sig_tx 
               
               
               );

  proc_clock : process
  begin
    sig_clk <= '0';  wait for 4 ns;
    sig_clk <= '1';  wait for 4 ns;
  end process;

  proc_stimulus : process
  begin
    sig_reset <= '1';
    wait for 200 ns;
    sig_reset <= '0';
    wait;
  end process;

end;