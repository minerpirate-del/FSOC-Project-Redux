library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

architecture arch_sim of gui_mailbox is
  constant const_msg : string(1 to 32) := "ABCDEFGHIJKLMNOPQRSTUVWXYZ012345";
begin
  port_tx           <= '1';
  port_to_gui_busy  <= '0';
  port_from_gui_len <= std_logic_vector(to_unsigned(32, gen_addr_bits+1));

  proc_trig : process
  begin
    port_from_gui_trig <= '0';
    wait for 4300 ns;
    wait until rising_edge(port_clk);
    port_from_gui_trig <= '1';
    wait until rising_edge(port_clk);
    port_from_gui_trig <= '0';
    wait;
  end process;

  -- same 1-clock read latency as the real RAM
  proc_rom : process (port_clk)
    variable v_idx : integer;
  begin
    if rising_edge(port_clk) then
      v_idx := to_integer(unsigned(port_from_gui_addr));
      if v_idx <= 31 then
        port_from_gui_data <= std_logic_vector(to_unsigned(character'pos(const_msg(v_idx + 1)), 8));
      else
        port_from_gui_data <= (others => '0');
      end if;
    end if;
  end process;
end arch_sim;