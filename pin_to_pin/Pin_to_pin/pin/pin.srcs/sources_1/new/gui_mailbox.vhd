-- gui_mailbox: black box between gui_chat.m (UART) and the rest of the design.
-- The top level never sees UART bits.  It only sees a message and its length.
--
-- Wire format to/from the PC (handled in here): UTF-8 text bytes, then 0x04.
--
-- FROM the GUI (the PC sent a message; top level should encode it and send it out)
--   port_from_gui_trig : 1-clock pulse, a complete message is ready
--   port_from_gui_len  : number of bytes in the message (held until the next one)
--   port_from_gui_addr : byte address to read   -> port_from_gui_data (1 clock later)
--   Copy the message out soon after the pulse: the next message overwrites it.
--   A message longer than the buffer is cut off at the buffer size.
--
-- TO the GUI (the top level received a message and wants it shown in the chat)
--   write the bytes with port_to_gui_addr / port_to_gui_data / port_to_gui_we
--   put the byte count on port_to_gui_len, then pulse port_to_gui_trig for 1 clock
--   do not write or trigger while port_to_gui_busy = '1'
--
-- Everything here runs on port_clk (12 MHz: 13 clocks per bit at 921600 baud).
-- Logic that talks to this block must run on the same clock, or cross clocks itself.

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity gui_mailbox is
  generic ( gen_addr_bits : positive := 16 );     -- buffer size = 2**bits bytes
  port ( port_clk : in  std_logic;                -- 12 MHz
         port_rx  : in  std_logic;
         port_tx  : out std_logic := '1';

         -- message from the GUI
         port_from_gui_trig : out std_logic;
         port_from_gui_len  : out std_logic_vector(gen_addr_bits downto 0);
         port_from_gui_addr : in  std_logic_vector(gen_addr_bits-1 downto 0);
         port_from_gui_data_ind: out std_logic_vector(0 downto 0):="1";
         port_from_gui_data : out std_logic_vector(7 downto 0);

         -- message to the GUI
         port_to_gui_trig : in  std_logic;
         port_to_gui_len  : in  std_logic_vector(gen_addr_bits downto 0);
         port_to_gui_addr : in  std_logic_vector(gen_addr_bits-1 downto 0);
         port_to_gui_data : in  std_logic_vector(7 downto 0);
         port_to_gui_we   : in  std_logic;
         port_to_gui_busy : out std_logic );
end gui_mailbox;

architecture arch of gui_mailbox is

signal sig_from_gui_data_ind: std_logic_vector(0 downto 0):="1";

  constant const_eot      : std_logic_vector(7 downto 0) := x"04";
  constant const_bit_clks : integer := 13;
  constant const_sample0  : integer := 20;
  constant const_stop_at  : integer := 124;

  type type_ram  is array (0 to 2**gen_addr_bits - 1) of std_logic_vector(7 downto 0);
  type type_send is ( s_idle, s_addr, s_wait_ram, s_load, s_arm, s_wait_tx,
                      s_eot, s_eot_arm, s_eot_wait );

  signal sig_rx_ram : type_ram;
  signal sig_tx_ram : type_ram;

  -- UART receiver
  signal sig_rx_d1, sig_rx_d2, sig_rx_d3 : std_logic := '1';
  signal sig_rx_cnt    : integer range 0 to 127 := 0;
  signal sig_rx_shift  : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_rx_byte   : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_rx_strobe : std_logic := '0';

  -- UART transmitter
  signal sig_tx_go     : std_logic := '0';
  signal sig_tx_byte   : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_tx_buf    : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_uart_busy : std_logic := '0';
  signal sig_tx_idx    : integer range 0 to 9  := 0;
  signal sig_tx_tick   : integer range 0 to 12 := 0;

  -- message from GUI: assembler
  signal sig_wr_cnt    : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_from_len  : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_from_trig : std_logic := '0';
  signal sig_rx_we     : std_logic := '0';
  signal sig_rx_waddr  : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '0');
  signal sig_rx_wdata  : std_logic_vector(7 downto 0) := (others => '0');

  -- message to GUI: sender
  signal sig_state    : type_send := s_idle;
  signal sig_busy     : std_logic := '0';
  signal sig_send_len : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_send_idx : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_tx_raddr : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '0');
  signal sig_tx_rdata : std_logic_vector(7 downto 0) := (others => '0');


signal sig_prev_addr : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '1');
signal sig_ind       : std_logic := '1';

-- after begin





begin

port_from_gui_data_ind(0) <= sig_ind;

  port_from_gui_trig <= sig_from_trig;
  port_from_gui_len  <= std_logic_vector(sig_from_len);
  port_to_gui_busy   <= sig_busy;

  ---------------------------------------------------------------- UART receive
  proc_uart_rx : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_rx_d1 <= port_rx;
      sig_rx_d2 <= sig_rx_d1;
      sig_rx_d3 <= sig_rx_d2;
      sig_rx_strobe <= '0';

      if sig_rx_cnt = 0 then
        if sig_rx_d3 = '0' then
          sig_rx_cnt <= 1;
        end if;
      elsif sig_rx_cnt = const_stop_at then
        if sig_rx_d3 = '1' then
          sig_rx_byte   <= sig_rx_shift;
          sig_rx_strobe <= '1';
          sig_rx_cnt    <= 0;
        end if;
      else
        sig_rx_cnt <= sig_rx_cnt + 1;
      end if;

      for k in 0 to 7 loop
        if sig_rx_cnt = const_sample0 + const_bit_clks * k then
          sig_rx_shift(k) <= sig_rx_d3;
        end if;
      end loop;
    end if;
  end process;

  ---------------------------------------------------------------- UART transmit
  proc_uart_tx : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_uart_busy = '0' then
        if sig_tx_go = '1' then
          sig_tx_buf    <= sig_tx_byte;
          sig_uart_busy <= '1';
          sig_tx_idx    <= 0;
          sig_tx_tick   <= 0;
          port_tx       <= '0';
        end if;
      else
        if sig_tx_tick = const_bit_clks - 1 then
          sig_tx_tick <= 0;
          if sig_tx_idx = 9 then
            sig_uart_busy <= '0';
          else
            sig_tx_idx <= sig_tx_idx + 1;
            if sig_tx_idx < 8 then
              port_tx <= sig_tx_buf(sig_tx_idx);
            else
              port_tx <= '1';
            end if;
          end if;
        else
          sig_tx_tick <= sig_tx_tick + 1;
        end if;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- message FROM the GUI
  proc_assemble : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_from_trig <= '0';
      sig_rx_we     <= '0';
      if sig_rx_strobe = '1' then
        if sig_rx_byte = const_eot then
          sig_from_len  <= sig_wr_cnt;
          sig_from_trig <= '1';
          sig_wr_cnt    <= (others => '0');
        elsif sig_wr_cnt(gen_addr_bits) = '0' then      -- room left in the buffer
          sig_rx_waddr <= std_logic_vector(sig_wr_cnt(gen_addr_bits-1 downto 0));
          sig_rx_wdata <= sig_rx_byte;
          sig_rx_we    <= '1';
          sig_wr_cnt   <= sig_wr_cnt + 1;
        end if;
      end if;
    end if;
  end process;

  proc_rx_ram : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_rx_we = '1' then
        sig_rx_ram(to_integer(unsigned(sig_rx_waddr))) <= sig_rx_wdata;
      end if;
      port_from_gui_data <= sig_rx_ram(to_integer(unsigned(port_from_gui_addr)));
     if port_from_gui_addr /= sig_prev_addr then
  sig_ind <= not sig_ind;
end if;
sig_prev_addr <= port_from_gui_addr;
    end if;
  end process;

  ---------------------------------------------------------------- message TO the GUI
  proc_tx_ram : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if port_to_gui_we = '1' then
        sig_tx_ram(to_integer(unsigned(port_to_gui_addr))) <= port_to_gui_data;
      end if;
      sig_tx_rdata <= sig_tx_ram(to_integer(unsigned(sig_tx_raddr)));
    end if;
  end process;

  proc_send : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_tx_go <= '0';

      case sig_state is

        when s_idle =>
          if port_to_gui_trig = '1' and sig_busy = '0' then
            sig_send_len <= unsigned(port_to_gui_len);
            sig_send_idx <= (others => '0');
            sig_busy     <= '1';
            if unsigned(port_to_gui_len) = 0 then
              sig_state <= s_eot;
            else
              sig_state <= s_addr;
            end if;
          end if;

        when s_addr =>
          sig_tx_raddr <= std_logic_vector(sig_send_idx(gen_addr_bits-1 downto 0));
          sig_state    <= s_wait_ram;

        when s_wait_ram =>
          sig_state <= s_load;

        when s_load =>
          sig_tx_byte <= sig_tx_rdata;
          sig_tx_go   <= '1';
          sig_state   <= s_arm;

        when s_arm =>
          sig_state <= s_wait_tx;

        when s_wait_tx =>
          if sig_uart_busy = '0' then
            if sig_send_idx + 1 = sig_send_len then
              sig_state <= s_eot;
            else
              sig_send_idx <= sig_send_idx + 1;
              sig_state    <= s_addr;
            end if;
          end if;

        when s_eot =>
          sig_tx_byte <= const_eot;
          sig_tx_go   <= '1';
          sig_state   <= s_eot_arm;

        when s_eot_arm =>
          sig_state <= s_eot_wait;

        when s_eot_wait =>
          if sig_uart_busy = '0' then
            sig_busy  <= '0';
            sig_state <= s_idle;
          end if;

      end case;
    end if;
  end process;

end arch;