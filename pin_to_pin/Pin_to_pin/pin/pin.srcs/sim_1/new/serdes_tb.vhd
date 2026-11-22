-- Testbench created online at:
--   https://www.doulos.com/knowhow/perl/vhdl-testbench-creation-using-perl/
-- Copyright Doulos Ltd

library IEEE;
use IEEE.Std_logic_1164.all;
use IEEE.Numeric_Std.all;

entity serdes_tb is
end;

architecture bench of serdes_tb is

  component serdes
      port (
          clk       : in  std_logic;
          valid_in  : in  std_logic;
          reset     : in  std_logic;
          data_in   : in  std_logic_vector(7 downto 0);
          valid_out : out std_logic;
          data_out  : out std_logic;
          ready     : out std_logic
      );
  end component;

  signal clk: std_logic:='0';
  signal valid_in: std_logic:='0';
  signal reset: std_logic:='1';
  signal data_in: std_logic_vector(7 downto 0):="11111111";
  signal valid_out: std_logic:='0';
  signal data_out: std_logic:='0';
  signal ready: std_logic:='0' ;

begin

  uut: serdes port map ( clk       => clk,
                             valid_in  => valid_in,
                             reset     => reset,
                             data_in   => data_in,
                             valid_out => valid_out,
                             data_out  => data_out,
                             ready     => ready );
                             
                             
                             process begin
                             
                             reset    <= '0';            -- active-low: start IN reset
    valid_in <= '1';            -- '1' = no request in this design
    data_in  <= "10110010";     -- recognizable pattern
    wait for 50 ns;
    reset    <= '1';            -- release reset
    wait for 30 ns;
    valid_in <= '0';            -- request one load (exactly one clock edge)
    wait for 10 ns;
    valid_in <= '1';
    wait for 200 ns;
                             wait for 10000 ns;
                             
                             end process;

process begin

clk<=not clk;
wait for 0.5 ns;

end process;


--  stimulus: process
--  begin

--    -- Put initialisation code here


--    -- Put test bench stimulus code here

--    wait;
--  end process;


end;
  