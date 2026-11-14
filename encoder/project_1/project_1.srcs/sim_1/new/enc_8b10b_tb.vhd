library IEEE;
use IEEE.Std_logic_1164.all;
use IEEE.Numeric_Std.all;

entity enc_8b10b_tb is
end;

architecture bench of enc_8b10b_tb is

  component enc_8b10b     
      port( 
          reset : in std_logic;
          clk : in std_logic ;
          ena : in std_logic ;
          KI : in std_logic ;
          datain : in std_logic_vector(7 downto 0);
          dataout : out std_logic_vector(9 downto 0)
          ); 
  end component;

  signal reset: std_logic:='1';
  signal clk: std_logic:='0';
  signal ena: std_logic:='0';
  signal KI: std_logic:='0';
  signal datain: std_logic_vector(7 downto 0):=(others=>'0');
  signal dataout: std_logic_vector(9 downto 0) ;

  constant clock_period: time := 10 ns;
  signal stop_the_clock: boolean;

begin

  uut: enc_8b10b port map ( reset   => reset,
                            clk     => clk,
                            ena     => ena,
                            KI      => KI,
                            datain  => datain,
                            dataout => dataout );
                            
                            
                            process begin
                            
                            clk<='1';
                            wait for 0.5ns;
                            clk<='0';
                            wait for 0.5 ns;
                            end process;
                            
                            process begin
                            reset<='1';
                            wait for 10 ns;
                            reset<='0';
                            ena<='1';
                            wait for 5 ns;
                            datain<= b"11110000" ;
                            wait for 5 ns;
                            ki <='0'; 
                           wait for 5 ns;
                           ki<='0';
                           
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