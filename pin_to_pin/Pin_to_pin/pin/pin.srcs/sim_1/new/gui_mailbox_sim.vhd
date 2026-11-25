library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use std.textio.all;

architecture arch_sim of gui_mailbox is

  signal sig_prev_addr : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '1');
  signal sig_ind       : std_logic := '1';

  constant const_msg1  : string(1 to 32) := "ABCDEFGHIJKLMNOPQRSTUVWXYZ012345";
  constant const_msg2  : string(1 to 16) := "hello from sim 2";

  signal sig_len       : natural := 32;      -- length the "gui" reports
  signal sig_second    : boolean := false;   -- false = message 1, true = message 2

type type_mon_ram is array (0 to 2**gen_addr_bits - 1) of std_logic_vector(7 downto 0);
signal sig_mon_ram    : type_mon_ram := (others => (others => '0'));
signal sig_mon_trig_d : std_logic := '0';

begin
  port_tx           <= '1';
  port_to_gui_busy  <= '0';
  port_from_gui_len <= std_logic_vector(to_unsigned(sig_len, gen_addr_bits+1));
  port_from_gui_data_ind(0) <= sig_ind;

  -- two messages: one at 4300 ns, a different one (shorter) at 5000 ns
  proc_trig : process
  begin
    port_from_gui_trig <= '0';

    -- message 1
    wait for 4300 ns;
    wait until rising_edge(port_clk);
    port_from_gui_trig <= '1';
    wait until rising_edge(port_clk);
    port_from_gui_trig <= '0';

    -- message 2 (len and contents change on the same edge as the trigger)
    wait for 5000 ns - now;
    wait until rising_edge(port_clk);
    sig_len            <= 16;
    sig_second         <= true;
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
      if port_from_gui_addr /= sig_prev_addr then
        sig_ind <= not sig_ind;               -- new address -> new data, flip
      end if;
      sig_prev_addr <= port_from_gui_addr;

      v_idx := to_integer(unsigned(port_from_gui_addr));
      if not sig_second then
        if v_idx <= 31 then
          port_from_gui_data <= std_logic_vector(to_unsigned(character'pos(const_msg1(v_idx + 1)), 8));
        else
          port_from_gui_data <= (others => '0');
        end if;
      else
        if v_idx <= 15 then
          port_from_gui_data <= std_logic_vector(to_unsigned(character'pos(const_msg2(v_idx + 1)), 8));
        else
          port_from_gui_data <= (others => '0');
        end if;
      end if;
    end if;
  end process;
  
  
    -- fake gui: records writes, prints the message when trig rises
  proc_monitor : process (port_clk)
    variable v_len  : integer;
    variable v_byte : integer;
    variable v_line : line;
  begin
    if rising_edge(port_clk) then
      if port_to_gui_we = '1' then
        sig_mon_ram(to_integer(unsigned(port_to_gui_addr))) <= port_to_gui_data;
      end if;

      sig_mon_trig_d <= port_to_gui_trig;

      if port_to_gui_trig = '1' and sig_mon_trig_d = '0' then   -- trig just rose
        v_len := to_integer(unsigned(port_to_gui_len));
        if v_len = 0 then
          report "GUI received an empty message" severity note;
        else
          for i in 0 to v_len - 1 loop
            v_byte := to_integer(unsigned(sig_mon_ram(i)));
            if v_byte >= 32 and v_byte <= 126 then
              write(v_line, character'val(v_byte));
            else
              write(v_line, '.');       -- non-printable shows as a dot
            end if;
          end loop;
          report "GUI received " & integer'image(v_len) & " bytes: " & v_line.all
            severity note;
          deallocate(v_line);
        end if;
      end if;
    end if;
  end process;
  
end arch_sim;