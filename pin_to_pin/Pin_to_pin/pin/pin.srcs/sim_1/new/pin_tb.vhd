-- Testbench created online at:
--   https://www.doulos.com/knowhow/perl/vhdl-testbench-creation-using-perl/
-- Copyright Doulos Ltd

library IEEE;
use IEEE.Std_logic_1164.all;
use IEEE.Numeric_Std.all;

entity pin_tb is
end;

architecture bench of pin_tb is

  component pin
    generic ( gen_clk_mult     : real     := 8.0;
              gen_clk_div      : positive := 1;
              gen_out_div      : real     := 1.0;
              gen_clkin_period : real     := 8.0 );
    port ( port_clk   : in std_logic;
           port_reset : in std_logic;
           port_data_out_ser  : out std_logic;
           port_data_in_des : in std_logic;
           port_rx : in  std_logic;
           port_tx : out std_logic;
          port_valid_in_des  : in  std_logic;
           port_data_out_des  : out std_logic_vector(7 downto 0);
           port_valid_out_des : out std_logic;
           port_valid_out_ser : out std_logic;
           port_dataout_enc : out std_logic_vector(9 downto 0);
           port_dataout_dec : out std_logic_vector(7 downto 0);
           port_ko          : out std_logic;
           port_code_err    : out std_logic;
           port_disp_err    : out std_logic
           );
  end component;

  signal port_clk: std_logic:='0';
  signal port_reset: std_logic:='1';
  signal port_data_out_ser: std_logic;
  signal port_data_in_des: std_logic;
  signal port_rx: std_logic;
  signal port_tx: std_logic;
  signal port_valid_in_des: std_logic;
  signal port_data_out_des: std_logic_vector(7 downto 0);
  signal port_valid_out_des: std_logic;
  signal port_valid_out_ser: std_logic;
  signal port_dataout_enc: std_logic_vector(9 downto 0);
  signal port_dataout_dec: std_logic_vector(7 downto 0);
  signal port_ko: std_logic;
  signal port_code_err: std_logic;
  signal port_disp_err: std_logic ;

  constant clock_period: time := 10 ns;
  signal stop_the_clock: boolean;

begin

  -- Insert values for generic parameters !!
  uut: pin generic map ( gen_clk_mult       => 62.5,
                         gen_clk_div        => 1,
                         gen_out_div        => 7.5,
                         gen_clkin_period   =>  83.333)
              port map ( port_clk           => port_clk,
                         port_reset         => port_reset,
                         port_data_out_ser  => port_data_out_ser,
                         port_data_in_des   => port_data_in_des,
                         port_rx            => port_rx,
                         port_tx            => port_tx,
                         port_valid_in_des  => port_valid_in_des,
                         port_data_out_des  => port_data_out_des,
                         port_valid_out_des => port_valid_out_des,
                         port_valid_out_ser => port_valid_out_ser,
                         port_dataout_enc   => port_dataout_enc,
                         port_dataout_dec   => port_dataout_dec,
                         port_ko            => port_ko,
                         port_code_err      => port_code_err,
                         port_disp_err      => port_disp_err );
                         
                         
                         process begin
                         wait for 100 ns;
                         
                         port_reset<='0';
                         
                         end process;
                         
                         
                               process begin
               port_clk<=not port_clk;
               
               wait for 4 ns;
               
               end process;

--  stimulus: process
--  begin

--    -- Put initialisation code here

--    port_reset <= '1';
--    wait for 5 ns;
--    port_reset <= '0';
--    wait for 5 ns;

--    -- Put test bench stimulus code here

--    stop_the_clock <= true;
--    wait;
--  end process;

--  clocking: process
--  begin
--    while not stop_the_clock loop
--      sig_fastclk <= '0', '1' after clock_period / 2;
--      wait for clock_period;
--    end loop;
--    wait;
--  end process;

end;
  