library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

-- Synthesizable stand-in for the mailbox: no UART, no RAM.
-- After a fixed number of port_clk cycles it "receives" message 1,
-- then later message 2.  Works in post-implementation timing sim and on the board.
architecture arch_test of gui_mailbox is

  -- wait times, in port_clk cycles.  At 12 MHz: 12 cycles = 1 us.
  constant const_t1 : natural := 1200;    -- 100 us after start (at 12 MHz)
  constant const_t2 : natural := 2400;    -- 200 us after start (at 12 MHz)

  type type_rom is array (0 to 31) of std_logic_vector(7 downto 0);

  -- runs at elaboration, so it is fine for synthesis
  function f_rom(s : string) return type_rom is
    variable v : type_rom := (others => (others => '0'));
  begin
    for i in s'range loop
      v(i - s'low) := std_logic_vector(to_unsigned(character'pos(s(i)), 8));
    end loop;
    return v;
  end function;

  constant const_rom1 : type_rom := f_rom("ABCDEFGHIJKLMNOPQRSTUVWXYZ012345");
  constant const_rom2 : type_rom := f_rom("hello from sim 2");

  signal sig_cnt       : unsigned(31 downto 0) := (others => '0');
  signal sig_trig      : std_logic := '0';
  signal sig_len       : natural range 0 to 32 := 32;
  signal sig_second    : std_logic := '0';

  signal sig_prev_addr : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '1');
  signal sig_ind       : std_logic := '1';

begin
  port_tx           <= '1';
  port_to_gui_busy  <= '0';
  port_from_gui_trig <= sig_trig;
  port_from_gui_len <= std_logic_vector(to_unsigned(sig_len, gen_addr_bits+1));
  port_from_gui_data_ind(0) <= sig_ind;

  proc_trig : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_trig <= '0';
      if sig_cnt /= x"FFFFFFFF" then
        sig_cnt <= sig_cnt + 1;
      end if;

      if sig_cnt = to_unsigned(const_t1, 32) then
        sig_trig <= '1';
      end if;

      if sig_cnt = to_unsigned(const_t2, 32) then
        sig_len    <= 16;          -- len and contents switch on the trigger edge
        sig_second <= '1';
        sig_trig   <= '1';
      end if;
    end if;
  end process;

  -- same 1-clock read latency as the real RAM
  proc_rom : process (port_clk)
    variable v_idx : integer;
  begin
    if rising_edge(port_clk) then
      if port_from_gui_addr /= sig_prev_addr then
        sig_ind <= not sig_ind;
      end if;
      sig_prev_addr <= port_from_gui_addr;

      v_idx := to_integer(unsigned(port_from_gui_addr));
      if v_idx <= 31 then
        if sig_second = '0' then
          port_from_gui_data <= const_rom1(v_idx);
        else
          port_from_gui_data <= const_rom2(v_idx);
        end if;
      else
        port_from_gui_data <= (others => '0');
      end if;
    end if;
  end process;
end arch_test;