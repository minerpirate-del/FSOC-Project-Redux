-- gui_mailbox: black box between gui_chat.m (UART) and the rest of the design.
-- The top level never sees UART bits.  It only sees a message and its length.
--
-- Wire format to/from the PC (handled in here): UTF-8 text bytes, then 0x04.
--
-- FROM the GUI (the PC sent a message; top level should encode it and send it out)
--   port_from_gui_trig : 1 GUI-clock pulse, a complete message is ready
--   port_from_gui_len  : number of bytes in the message (held until the next one)
--   port_from_gui_addr : byte address to read   -> port_from_gui_data (1 clock later)
--   A message longer than the buffer is cut off at the buffer size.
--
-- TO the GUI (the top level received a message and wants it shown in the chat)
--   write the bytes with port_to_gui_addr / port_to_gui_data / port_to_gui_we
--   put the byte count on port_to_gui_len, then pulse port_to_gui_trig
--
-- DELIVERY HANDSHAKE (all of it lives in proc_link below; the PC and pin know nothing about it)
--   A = side whose PC typed the message, B = the other side.
--     1. A -> B : the message                     B holds it, does not show it yet
--     2. B -> A : the same message back (echo)    A compares it byte for byte
--     3. A -> B : AUTH  (one byte, 0xFD)          B shows the message on its PC
--     4. B -> A : AUTH back                       A tells its PC "SENT"
--   No echo / bad echo -> A resends the message.  No AUTH back -> A resends AUTH.
--   After const_max_tries of either, A tells its PC "NOT DELIVERED".
--   B drops a held message if no AUTH comes within the hold timeout.
--   B echoes a held message at most const_max_tries times, so junk (e.g. garbage from pin's
--   receiver while it locks at power-up) cannot bounce back and forth forever.
--
-- Reserved bytes (none of them can appear in UTF-8 text):
--   0xFD  AUTH on the link.  Pin must send it with the K flag set (K29.7).
--   0xF8  to the PC: message delivered        0xF9  to the PC: not delivered
--   Both are sent as a one-byte message: [F8 04] or [F9 04].
--
-- GUI SPEED SWITCH: flip const_gui_slow below.
--   false -> GUI at 12 MHz, UART 921600 baud
--   true  -> GUI at  1 MHz, UART 76923 baud  (12 MHz / 12 clocks, 13 GUI clocks per bit)
--   Everything stays on port_clk; the state machines just advance on a 1-in-12 clock enable,
--   so no new clock or constraints.  The RAMs and the to-GUI trigger catcher stay on the raw
--   12 MHz clock so short pulses from the fast domains are not missed.  The PC side
--   (gui_chat.m) must use the matching baud.

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity gui_mailbox is
  generic ( gen_addr_bits  : positive := 16;      -- buffer size = 2**bits bytes
            gen_timeout_ms : positive := 500 );   -- wait this long for an echo / AUTH back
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

  ---------------- GUI SPEED SWITCH ----------------
  constant const_gui_slow : boolean := true;   -- false = 12 MHz, true = 1 MHz
  --------------------------------------------------
  function f_ce_div (slow : boolean) return positive is
  begin
    if slow then return 12; else return 1; end if;
  end function;
  constant const_ce_div   : positive := f_ce_div(const_gui_slow);

  constant const_eot      : std_logic_vector(7 downto 0) := x"04";
  constant const_bit_clks : integer := 13;              -- GUI clocks per UART bit
  constant const_sample0  : integer := 20;
  constant const_stop_at  : integer := 124;

  -- [NEW] handshake
  constant const_auth      : std_logic_vector(7 downto 0) := x"FD";  -- K29.7 on the link
  constant const_st_sent   : std_logic_vector(7 downto 0) := x"F8";  -- to PC: delivered
  constant const_st_fail   : std_logic_vector(7 downto 0) := x"F9";  -- to PC: not delivered
  constant const_max_tries : integer := 3;
  constant const_tick_hz   : integer := 12_000_000 / const_ce_div;   -- GUI clocks per second
  constant const_timeout   : integer := (const_tick_hz / 1000) * gen_timeout_ms;
  constant const_hold_time : integer := 4 * const_timeout;  -- B outlasts all of A's retries

  type type_ram  is array (0 to 2**gen_addr_bits - 1) of std_logic_vector(7 downto 0);
  type type_send is ( s_idle, s_addr, s_wait_ram, s_load, s_arm, s_wait_tx,
                      s_eot, s_eot_arm, s_eot_wait );
  -- [NEW]
  type type_link is ( l_idle, l_wait_echo, l_cmp_addr, l_cmp_wait, l_cmp_chk,
                      l_retry, l_wait_auth, l_hold, l_show );
  type type_src  is ( src_mine, src_theirs, src_auth );   -- what pin reads on port_from_gui_data

  signal sig_rx_ram : type_ram;
  signal sig_tx_ram : type_ram;

  -- GUI clock enable
  signal sig_ce      : std_logic := '1';
  signal sig_ce_cnt  : integer range 0 to const_ce_div - 1 := 0;

  -- "to GUI" trigger catcher (raw clock, toggle handshake into the slow GUI clock)
  signal sig_trig_s1, sig_trig_s2, sig_trig_s3 : std_logic := '0';
  signal sig_trig_tog : std_logic := '0';   -- flips on every rising edge of port_to_gui_trig
  signal sig_trig_ack : std_logic := '0';   -- GUI side copy; differs from tog while a trigger is pending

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
  signal sig_gui_len   : unsigned(gen_addr_bits downto 0) := (others => '0');  -- [NEW] was sig_from_len
  signal sig_gui_trig  : std_logic := '0';                                      -- [NEW] was sig_from_trig
  signal sig_rx_we     : std_logic := '0';
  signal sig_rx_waddr  : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '0');
  signal sig_rx_wdata  : std_logic_vector(7 downto 0) := (others => '0');

  -- message to GUI: sender
  signal sig_state    : type_send := s_idle;
  signal sig_busy     : std_logic := '0';
  signal sig_send_len : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_send_idx : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_send_stat: std_logic := '0';                                  -- [NEW]
  signal sig_stat_byte: std_logic_vector(7 downto 0) := (others => '0');   -- [NEW]
  signal sig_tx_raddr : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '0');
  signal sig_tx_rdata : std_logic_vector(7 downto 0) := (others => '0');

  -- [NEW] link state machine
  signal sig_link      : type_link := l_idle;
  signal sig_src       : type_src  := src_mine;
  signal sig_from_trig : std_logic := '0';
  signal sig_from_len  : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_my_len    : unsigned(gen_addr_bits downto 0) := (others => '0');  -- what I sent
  signal sig_their_len : unsigned(gen_addr_bits downto 0) := (others => '0');  -- what I'm holding
  signal sig_gui_pend  : std_logic := '0';
  signal sig_tries     : integer range 0 to const_max_tries := 0;
  signal sig_echoes    : integer range 0 to const_max_tries := 0;   -- echoes sent for the held message
  signal sig_timer     : integer range 0 to const_hold_time := 0;
  signal sig_cmp_idx   : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_cmp_addr  : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '0');
  signal sig_comparing : boolean;
  signal sig_rx_raddr  : std_logic_vector(gen_addr_bits-1 downto 0);
  signal sig_tx_ra     : std_logic_vector(gen_addr_bits-1 downto 0);
  signal sig_rx_rdata  : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_last_auth : std_logic := '0';
  signal sig_show_go   : std_logic := '0';
  signal sig_show_stat : std_logic := '0';   -- '1' = send a status byte, '0' = send the held message
  signal sig_show_byte : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_show_len  : unsigned(gen_addr_bits downto 0) := (others => '0');


signal sig_prev_addr : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '1');
signal sig_ind       : std_logic := '1';

begin

port_from_gui_data_ind(0) <= sig_ind;

  port_from_gui_trig <= sig_from_trig;
  port_from_gui_len  <= std_logic_vector(sig_from_len);
  port_to_gui_busy   <= sig_busy;

  ---------------------------------------------------------------- [NEW] read port routing
  -- pin reads one of three things through port_from_gui_data, picked by the link FSM:
  --   my message (rx_ram), their message to echo back (tx_ram), or the AUTH byte.
  -- While comparing, the link FSM borrows both RAM read addresses (pin is idle then).
  sig_comparing <= sig_link = l_cmp_addr or sig_link = l_cmp_wait or sig_link = l_cmp_chk;

  sig_rx_raddr <= sig_cmp_addr when sig_comparing else port_from_gui_addr;

  sig_tx_ra    <= sig_cmp_addr       when sig_comparing else
                  port_from_gui_addr when sig_src = src_theirs else
                  sig_tx_raddr;

  port_from_gui_data <= sig_rx_rdata when sig_src = src_mine   else
                        sig_tx_rdata when sig_src = src_theirs else
                        const_auth;

  ---------------------------------------------------------------- GUI clock enable
  proc_ce : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_ce_cnt = const_ce_div - 1 then
        sig_ce_cnt <= 0;
        sig_ce     <= '1';
      else
        sig_ce_cnt <= sig_ce_cnt + 1;
        sig_ce     <= '0';
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- UART receive
  -- input synchroniser runs on the raw clock
  proc_rx_sync : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_rx_d1 <= port_rx;
      sig_rx_d2 <= sig_rx_d1;
      sig_rx_d3 <= sig_rx_d2;
    end if;
  end process;

  proc_uart_rx : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_ce = '1' then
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
    end if;
  end process;

  ---------------------------------------------------------------- UART transmit
  proc_uart_tx : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_ce = '1' then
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
    end if;
  end process;

  ---------------------------------------------------------------- message FROM the GUI
  -- [CHANGED] only reports "the PC typed a message"; the link FSM decides when pin sends it
  proc_assemble : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_ce = '1' then
        sig_gui_trig <= '0';
        sig_rx_we    <= '0';
        if sig_rx_strobe = '1' then
          if sig_rx_byte = const_eot then
            sig_gui_len   <= sig_wr_cnt;
            sig_gui_trig  <= '1';
            sig_wr_cnt    <= (others => '0');
          elsif sig_wr_cnt(gen_addr_bits) = '0' then      -- room left in the buffer
            sig_rx_waddr <= std_logic_vector(sig_wr_cnt(gen_addr_bits-1 downto 0));
            sig_rx_wdata <= sig_rx_byte;
            sig_rx_we    <= '1';
            sig_wr_cnt   <= sig_wr_cnt + 1;
          end if;
        end if;
      end if;
    end if;
  end process;

  -- RAM stays on the raw clock: sig_rx_we is held for const_ce_div clocks, so the same
  -- byte is simply written const_ce_div times to the same address, which is harmless.
  -- [CHANGED] reads through sig_rx_raddr (pin's address, or the compare address)
  proc_rx_ram : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_rx_we = '1' then
        sig_rx_ram(to_integer(unsigned(sig_rx_waddr))) <= sig_rx_wdata;
      end if;
      sig_rx_rdata <= sig_rx_ram(to_integer(unsigned(sig_rx_raddr)));
     if port_from_gui_addr /= sig_prev_addr then
  sig_ind <= not sig_ind;
end if;
sig_prev_addr <= port_from_gui_addr;
    end if;
  end process;

  ---------------------------------------------------------------- message TO the GUI
  -- RAM on the raw clock so a short write enable from a fast domain is never missed
  -- [CHANGED] an AUTH byte is not stored (it would overwrite byte 0 of a held message);
  --           it only sets sig_last_auth.  Reads go through sig_tx_ra.
  proc_tx_ram : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if port_to_gui_we = '1' then
        if port_to_gui_data = const_auth then
          sig_last_auth <= '1';
        else
          sig_tx_ram(to_integer(unsigned(port_to_gui_addr))) <= port_to_gui_data;
          sig_last_auth <= '0';
        end if;
      end if;
      sig_tx_rdata <= sig_tx_ram(to_integer(unsigned(sig_tx_ra)));
    end if;
  end process;

  -- trigger catcher on the raw clock: any rising edge of port_to_gui_trig, however short
  -- compared with the (slow) GUI clock, flips sig_trig_tog.
  proc_trig_cap : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_trig_s1 <= port_to_gui_trig;
      sig_trig_s2 <= sig_trig_s1;
      sig_trig_s3 <= sig_trig_s2;
      if sig_trig_s2 = '1' and sig_trig_s3 = '0' then
        sig_trig_tog <= not sig_trig_tog;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- [NEW] link handshake
  proc_link : process (port_clk)
    variable v_new  : boolean;   -- pin handed us a message that we haven't looked at yet
    variable v_auth : boolean;   -- ...and it is an AUTH
    variable v_len  : unsigned(gen_addr_bits downto 0);
  begin
    if rising_edge(port_clk) then
      if sig_ce = '1' then
        sig_from_trig <= '0';
        sig_show_go   <= '0';
        if sig_gui_trig = '1' then         -- the PC typed a message: remember it
          sig_gui_pend <= '1';
        end if;
        if sig_timer /= 0 then              -- timer counts down to 0
          sig_timer <= sig_timer - 1;
        end if;

        v_len  := unsigned(port_to_gui_len);
        v_new  := (sig_trig_tog xor sig_trig_ack) = '1';
        v_auth := v_new and v_len = 1 and sig_last_auth = '1';

        case sig_link is

          when l_idle =>
            -- wait until the PC sender is free: it may still be reading tx_ram
            if sig_busy = '0' and sig_show_go = '0' then
              if v_new then
                sig_trig_ack <= sig_trig_tog;
                if not v_auth and v_len /= 0 then
                  -- B: their message arrived. Echo it back, hold it until AUTH.
                  sig_their_len <= v_len;
                  sig_src       <= src_theirs;
                  sig_from_len  <= v_len;
                  sig_from_trig <= '1';
                  sig_echoes    <= 1;
                  sig_timer     <= const_hold_time;
                  sig_link      <= l_hold;
                end if;                       -- a stray AUTH is ignored
              elsif sig_gui_pend = '1' then
                -- A: the PC typed a message. Send it, wait for the echo.
                sig_gui_pend  <= '0';
                sig_my_len    <= sig_gui_len;
                sig_src       <= src_mine;
                sig_from_len  <= sig_gui_len;
                sig_from_trig <= '1';
                sig_tries     <= 1;
                sig_timer     <= const_timeout;
                sig_link      <= l_wait_echo;
              end if;
            end if;

          when l_wait_echo =>
            if v_new then
              sig_trig_ack <= sig_trig_tog;
              if not v_auth then
                if v_len = sig_my_len then
                  sig_cmp_idx <= (others => '0');
                  sig_link    <= l_cmp_addr;
                else
                  sig_link    <= l_retry;    -- wrong length, no point comparing
                end if;
              end if;
            elsif sig_timer = 0 then
              sig_link <= l_retry;           -- echo never came back
            end if;

          -- compare echo (tx_ram) with my message (rx_ram), 1 clock RAM latency
          when l_cmp_addr =>
            sig_cmp_addr <= std_logic_vector(sig_cmp_idx(gen_addr_bits-1 downto 0));
            sig_link     <= l_cmp_wait;

          when l_cmp_wait =>
            sig_link <= l_cmp_chk;

          when l_cmp_chk =>
            if sig_rx_rdata /= sig_tx_rdata then
              sig_link <= l_retry;
            elsif sig_cmp_idx + 1 = sig_my_len then
              -- echo matches: send AUTH
              sig_src       <= src_auth;
              sig_from_len  <= to_unsigned(1, sig_from_len'length);
              sig_from_trig <= '1';
              sig_tries     <= 1;
              sig_timer     <= const_timeout;
              sig_link      <= l_wait_auth;
            else
              sig_cmp_idx <= sig_cmp_idx + 1;
              sig_link    <= l_cmp_addr;
            end if;

          when l_retry =>
            if sig_tries = const_max_tries then
              sig_show_stat <= '1';
              sig_show_byte <= const_st_fail;
              sig_link      <= l_show;
            else
              sig_tries     <= sig_tries + 1;
              sig_src       <= src_mine;
              sig_from_len  <= sig_my_len;
              sig_from_trig <= '1';
              sig_timer     <= const_timeout;
              sig_link      <= l_wait_echo;
            end if;

          when l_wait_auth =>
            if v_new then
              sig_trig_ack <= sig_trig_tog;
              if v_auth then
                -- AUTH came back: delivered
                sig_show_stat <= '1';
                sig_show_byte <= const_st_sent;
                sig_link      <= l_show;
              end if;
            elsif sig_timer = 0 then
              if sig_tries = const_max_tries then
                sig_show_stat <= '1';
                sig_show_byte <= const_st_fail;
                sig_link      <= l_show;
              else
                sig_tries     <= sig_tries + 1;  -- resend AUTH only, never the message
                sig_from_trig <= '1';
                sig_timer     <= const_timeout;
              end if;
            end if;

          when l_hold =>
            if v_new then
              sig_trig_ack <= sig_trig_tog;
              if v_auth then
                -- AUTH: send it back, then put the held message on the PC
                sig_src       <= src_auth;
                sig_from_len  <= to_unsigned(1, sig_from_len'length);
                sig_from_trig <= '1';
                sig_show_stat <= '0';
                sig_show_len  <= sig_their_len;
                sig_link      <= l_show;
              elsif v_len /= 0 and sig_echoes < const_max_tries then
                -- they resent the message (our echo got lost or garbled): echo the new copy.
                -- At most const_max_tries echoes per held message: the sender never tries more
                -- often than that, so anything beyond is junk bouncing between two receivers
                -- (or between us and ourselves in loopback). Stop echoing and let it time out.
                sig_their_len <= v_len;
                sig_from_len  <= v_len;
                sig_from_trig <= '1';
                sig_echoes    <= sig_echoes + 1;
                sig_timer     <= const_hold_time;
              end if;
            elsif sig_timer = 0 then
              sig_link <= l_idle;              -- AUTH never came: drop the message
            end if;

          when l_show =>
            -- hand a job to the PC sender (proc_send)
            if sig_busy = '0' then
              sig_show_go <= '1';
              sig_link    <= l_idle;
            end if;

        end case;
      end if;
    end if;
  end process;

  ---------------------------------------------------------------- PC sender
  -- [CHANGED] started by the link FSM (sig_show_go) instead of the raw pin trigger.
  -- Sends either the held message from tx_ram, or one status byte, then EOT.
  proc_send : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_ce = '1' then
        sig_tx_go <= '0';

        case sig_state is

          when s_idle =>
            if sig_show_go = '1' then
              sig_send_stat <= sig_show_stat;
              sig_stat_byte <= sig_show_byte;
              sig_send_idx  <= (others => '0');
              sig_busy      <= '1';
              if sig_show_stat = '1' then
                sig_send_len <= to_unsigned(1, sig_send_len'length);
                sig_state    <= s_load;       -- no RAM read for a status byte
              else
                sig_send_len <= sig_show_len;
                sig_state    <= s_addr;
              end if;
            end if;

          when s_addr =>
            sig_tx_raddr <= std_logic_vector(sig_send_idx(gen_addr_bits-1 downto 0));
            sig_state    <= s_wait_ram;

          when s_wait_ram =>
            sig_state <= s_load;

          when s_load =>
            if sig_send_stat = '1' then
              sig_tx_byte <= sig_stat_byte;
            else
              sig_tx_byte <= sig_tx_rdata;
            end if;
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
    end if;
  end process;

end arch;