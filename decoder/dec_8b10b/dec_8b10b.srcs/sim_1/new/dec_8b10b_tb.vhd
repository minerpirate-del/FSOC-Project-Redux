library IEEE;
use IEEE.Std_logic_1164.all;
use IEEE.Numeric_Std.all;

entity dec_8b10b_tb is
end;

architecture bench of dec_8b10b_tb is

  component dec_8b10b	 
      port( 
          reset : in std_logic;
          clk : in std_logic;
          datain : in std_logic_vector(9 downto 0);
          ena : in std_logic;
          ko : out std_logic ;
          dataout : out std_logic_vector(7 downto 0);
          code_err : out std_logic;
          disp_err : out std_logic
      ); 
  end component;

  signal reset: std_logic:='1';
  signal clk: std_logic:='0';
  signal datain: std_logic_vector(9 downto 0);
  signal ena: std_logic:='1';
  signal ko: std_logic:='0';
  signal dataout: std_logic_vector(7 downto 0);
  signal code_err: std_logic;
  signal disp_err: std_logic ;

  constant clock_period: time := 10 ns;
  signal stop_the_clock: boolean;

begin

  uut: dec_8b10b port map ( reset    => reset,
                            clk      => clk,
                            datain   => datain,
                            ena      => ena,
                            ko       => ko,
                            dataout  => dataout,
                            code_err => code_err,
                            disp_err => disp_err );

process begin 
clk<=not clk;
wait for 0.5 ns;
end process;

process begin
wait for 5 ns;
reset<='0';
datain<="0011111010";

wait for 10000 ns;
end process;



--  stimulus: process
--  begin

--    -- Put initialisation code here

--    reset <= '1';
--    wait for 5 ns;
--    reset <= '0';
--    wait for 5 ns;

--    -- Put test bench stimulus code here

--    stop_the_clock <= true;
--    wait;
--  end process;

--  clocking: process
--  begin
--    while not stop_the_clock loop
--      clk <= '0', '1' after clock_period / 2;
--      wait for clock_period;
--    end loop;
--    wait;
--  end process;

end;