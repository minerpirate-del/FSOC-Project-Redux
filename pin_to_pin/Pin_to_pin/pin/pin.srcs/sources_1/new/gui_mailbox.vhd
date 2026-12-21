-- gui_mailbox: black box between gui_chat.m (UART) and the rest of the design.
-- The top level never sees UART bits.  It only sees a message and its length.
--
-- Wire format to/from the PC (handled in here): UTF-8 text bytes, then 0x04.
--
-- [RSA] Encryption sits between the PC UART and the link; pin and the handshake are unchanged.
--   PC -> board : text goes into a plaintext buffer.  proc_enc cuts it into blocks of RSA_WIDTH/8 - 2 bytes
--                 (62 for 512-bit keys): block = 00 | n | bytes (n = bytes used, rest zero), encrypts each with the
--                 OTHER site's public key (RSA_WIDTH bits, e = 65537), writes RSA_WIDTH/4 hex chars per block
--                 into rx_ram.  Only then does the link FSM see "the PC typed a message".
--                 Hex keeps 0xFD (AUTH) and 0x04 (EOT) out of the link.
--   board -> PC : after AUTH (handshake exactly as before) proc_send decrypts the held hex
--                 block by block with OUR private key and streams the plaintext to the PC.
--                 A block that does not decrypt to a valid 00|n|... block prints "[bad block]"
--                 (that means the two boards' rsa_keys site switches do not pair up).
--   Max message = (2**gen_addr_bits / 128) * 62 bytes = 31744 for 16 address bits, 512-bit keys (the hex
--   ciphertext then just fills rx_ram); longer input is cut off, like before.
--   [RSA CLOCK] The two RSA cores run on their own fast clock from an MMCM inside this file:
--   12 MHz x 50 / gen_rsa_div  (3.0 -> 200 MHz, 4.0 -> 150 MHz, 5.0 -> 120 MHz).
--   Everything else stays on port_clk exactly as before.  The only crossings are:
--     start : the 12 MHz side flips sig_*_req; the fast side syncs it (2 flops) and pulses start.
--     done  : the fast side copies req into sig_*_ack; the 12 MHz side syncs it and sees
--             ack = req.  The operand and the result are held still the whole time, so
--             nothing else needs syncing.  The .xdc must declare the RSA clock asynchronous.
--   gen_sim = true replaces the MMCM with a behavioural clock (for GHDL; no UNISIM needed).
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
--   0xFA  to the PC: link statistics  [FA][36 hex chars][04]
--   0xF7  to the PC: why a try failed [F7][reason][try][5 hex: a][2 hex: b][2 hex: c][04]
--           reason 'T' no echo (timeout)      'L' echo wrong length   (a = echo length)
--                  'M' echo byte mismatch     (a = index, b = byte I sent, c = byte that came back)
--                  'A' no AUTH back (timeout)
--                  'H' (receiver side) held message dropped, AUTH never came (a = held length)
--           try    ASCII digit: which try failed ('1', '2', ...)
--   [MODE]  [F6][p][04] / [F6][c][04] from the PC: switch this board to PT mode / CT mode.
--           Reply [F5][p or c][P or C][04] (the mode now in force).
--           CT mode (power-up default): send encrypted, decrypt what arrives (as described above).
--           PT mode: send the typed bytes as they are, show what arrives as it is.
--           Mismatched boards on purpose show garbage: CT -> PT prints the hex ciphertext,
--           PT -> CT prints "[bad block]" (raw text is not a valid encrypted block).
--   [PT/CT] 0xF6  from the PC: request  [F6][P or C][04]     (P = plaintext, C = ciphertext)
--           0xF5  to the PC:   reply    [F5][P or C][S, R or -][bytes...][04]
--           S = the last message was one this board sent, R = one it received, - = none yet.
--           The board keeps "the last message" itself, so the GUI can be closed and reopened
--           and still asks for (and gets) the right thing.  Plaintext of a received message is
--           decrypted again from the held ciphertext when asked for.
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
use work.rsa_keys.all;

entity gui_mailbox is
  generic ( gen_addr_bits  : positive := 16;      -- buffer size = 2**bits bytes
            gen_timeout_ms : positive := 500;     -- wait this long for an echo / AUTH back
            gen_site_green : boolean  := const_site_green;   -- [RSA] set in rsa_keys.vhd
            gen_rsa_div    : real     := 4.0;     -- [RSA CLOCK] 600 MHz VCO / this (4.0 = 150 MHz; 3.0 failed timing)
            gen_sim        : boolean  := false ); -- [RSA CLOCK] true = no MMCM (simulation only)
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
         port_to_gui_busy : out std_logic;
         -- link statistics from pin (new snapshot whenever port_stats_tog flips)
         port_stats       : in  std_logic_vector(143 downto 0) := (others => '0');
         port_stats_tog   : in  std_logic := '0' );
end gui_mailbox;

architecture arch of gui_mailbox is




signal sig_from_gui_data_ind: std_logic_vector(0 downto 0):="1";

  -- received byte hand-off from pin's rx clock
  signal sig_we_s1, sig_we_s2, sig_we_s3 : std_logic := '0';
  signal sig_wdata_l : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_waddr_l : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '0');
  signal sig_wr_go   : std_logic := '0';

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

  -- handshake
  constant const_auth      : std_logic_vector(7 downto 0) := x"FD";  -- K29.7 on the link
  constant const_st_sent   : std_logic_vector(7 downto 0) := x"F8";  -- to PC: delivered
  constant const_st_fail   : std_logic_vector(7 downto 0) := x"F9";  -- to PC: not delivered
  constant const_max_tries : integer := 3;
  constant const_tick_hz   : integer := 12_000_000 / const_ce_div;   -- GUI clocks per second
  constant const_timeout   : integer := (const_tick_hz / 1000) * gen_timeout_ms;
  constant const_hold_time : integer := 4 * const_timeout;  -- B outlasts all of A's retries

  -- [RSA] keys and block format
  function f_pick (g : boolean; a, b : rsa_word) return rsa_word is
  begin
    if g then return a; else return b; end if;
  end function;
  constant const_my_n   : rsa_word := f_pick(gen_site_green, RSA_GREEN_N, RSA_BLUE_N);
  constant const_my_d   : rsa_word := f_pick(gen_site_green, RSA_GREEN_D, RSA_BLUE_D);
  constant const_peer_n : rsa_word := f_pick(gen_site_green, RSA_BLUE_N,  RSA_GREEN_N);
  constant const_blk_plain : integer := RSA_WIDTH / 8 - 2;   -- plaintext bytes per block (62 @ 512)
  constant const_blk_hex   : integer := RSA_WIDTH / 4;       -- hex chars per encrypted block (128 @ 512)
  constant const_plain_max : integer := (2**gen_addr_bits / const_blk_hex) * const_blk_plain; -- 31744 @ 16 bits, 512-bit keys
  constant const_pbits     : integer := gen_addr_bits - 1;              -- plaintext buffer = half of rx_ram
  constant const_word_bits : integer := 64;     -- RSA adder width: 64 is comfortable at 200 MHz
  constant const_bad_text  : std_logic_vector(87 downto 0) := x"5B62616420626C6F636B5D"; -- "[bad block]"

  function f_hex_ascii (n : unsigned(3 downto 0)) return std_logic_vector is
  begin
    if n < 10 then return std_logic_vector(to_unsigned(48, 8) + n);
    else           return std_logic_vector(to_unsigned(55, 8) + n); end if;   -- 'A' = 65
  end function;
  function f_is_hex (b : std_logic_vector(7 downto 0)) return boolean is
  begin
    return (unsigned(b) >= 48 and unsigned(b) <= 57) or (unsigned(b) >= 65 and unsigned(b) <= 70);
  end function;
  function f_hex_val (b : std_logic_vector(7 downto 0)) return unsigned is
  begin
    if unsigned(b) <= 57 then return resize(unsigned(b) - 48, 4);
    else                      return resize(unsigned(b) - 55, 4); end if;
  end function;


  type type_ram  is array (0 to 2**gen_addr_bits - 1) of std_logic_vector(7 downto 0);
  type type_pram is array (0 to 2**const_pbits - 1) of std_logic_vector(7 downto 0);

  -- [RSA CLOCK] Xilinx primitives, declared here so this file does not need the UNISIM library
  component MMCME2_BASE
    generic ( CLKIN1_PERIOD    : real    := 0.0;
              CLKFBOUT_MULT_F  : real    := 5.0;
              DIVCLK_DIVIDE    : integer := 1;
              CLKOUT0_DIVIDE_F : real    := 1.0 );
    port ( CLKIN1   : in  std_logic;
           CLKFBIN  : in  std_logic;
           RST      : in  std_logic;
           PWRDWN   : in  std_logic;
           CLKOUT0  : out std_logic;
           CLKFBOUT : out std_logic;
           LOCKED   : out std_logic );
  end component;
  component BUFG
    port ( I : in std_logic; O : out std_logic );
  end component;
  type type_send is ( s_idle, s_addr, s_wait_ram, s_load, s_arm, s_wait_tx,
                      s_eot, s_eot_arm, s_eot_wait,
                      -- [RSA] decrypt held hex block by block and stream it out
                      s_dec_blk, s_dec_addr, s_dec_wait, s_dec_load, s_dec_check,
                      s_dec_start, s_dec_rsa, s_bad, s_out_load, s_out_arm, s_out_wait, s_next );
  type type_enc  is ( e_idle, e_blk, e_addr, e_wait, e_load, e_start, e_rsa, e_hex, e_done,
                      e_cp_addr, e_cp_wait, e_cp_write );   -- [MODE] PT: plain copy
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
  signal sig_gui_len   : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_gui_trig  : std_logic := '0';
  signal sig_rx_we     : std_logic := '0';
  signal sig_rx_waddr  : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '0');
  signal sig_rx_wdata  : std_logic_vector(7 downto 0) := (others => '0');

  -- message to GUI: sender
  signal sig_state    : type_send := s_idle;
  signal sig_busy     : std_logic := '0';
  signal sig_send_len : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_send_idx : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_send_stat: std_logic := '0';
  signal sig_stat_byte: std_logic_vector(7 downto 0) := (others => '0');
  signal sig_tx_raddr : std_logic_vector(gen_addr_bits-1 downto 0) := (others => '0');
  signal sig_tx_rdata : std_logic_vector(7 downto 0) := (others => '0');

  -- link state machine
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

  -- link statistics packet: [FA][36 hex chars][EOT]
  constant const_stats_tag : std_logic_vector(7 downto 0) := x"FA";
  constant const_stats_len : integer := 37;            -- tag + 36 hex characters
  signal sig_st_s1, sig_st_s2, sig_st_s3 : std_logic := '0';
  signal sig_stats_hold  : std_logic_vector(143 downto 0) := (others => '0');
  signal sig_stats_seen  : std_logic := '0';           -- flips on every new snapshot
  signal sig_stats_ack   : std_logic := '0';           -- proc_send copy; differs while one is waiting
  signal sig_stats_shift : std_logic_vector(143 downto 0) := (others => '0');
  signal sig_send_stats  : std_logic := '0';

  -- failure report packet: [F7][reason][try][5 hex a][2 hex b][2 hex c][EOT]
  constant const_dbg_tag : std_logic_vector(7 downto 0) := x"F7";
  constant const_dbg_len : integer := 12;              -- tag + reason + try + 9 hex characters
  constant const_r_timeout : std_logic_vector(7 downto 0) := x"54";  -- 'T'
  constant const_r_length  : std_logic_vector(7 downto 0) := x"4C";  -- 'L'
  constant const_r_mismatch: std_logic_vector(7 downto 0) := x"4D";  -- 'M'
  constant const_r_auth    : std_logic_vector(7 downto 0) := x"41";  -- 'A'
  constant const_r_hold    : std_logic_vector(7 downto 0) := x"48";  -- 'H'
  signal sig_dbg_reason : std_logic_vector(7 downto 0)  := (others => '0');  -- written by proc_link
  signal sig_dbg_try    : std_logic_vector(7 downto 0)  := (others => '0');
  signal sig_dbg_a      : std_logic_vector(19 downto 0) := (others => '0');
  signal sig_dbg_b      : std_logic_vector(7 downto 0)  := (others => '0');
  signal sig_dbg_c      : std_logic_vector(7 downto 0)  := (others => '0');
  signal sig_dbg_seen   : std_logic := '0';            -- proc_link flips it for every new report
  signal sig_dbg_ack    : std_logic := '0';            -- proc_send copy; differs while one is waiting
  signal sig_dbgl_reason: std_logic_vector(7 downto 0)  := (others => '0');  -- proc_send's copy while sending
  signal sig_dbgl_try   : std_logic_vector(7 downto 0)  := (others => '0');
  signal sig_dbg_shift  : std_logic_vector(35 downto 0) := (others => '0');
  signal sig_send_dbg   : std_logic := '0';

  function f_hex (n : std_logic_vector(3 downto 0)) return std_logic_vector is
    variable v : integer;
  begin
    v := to_integer(unsigned(n));
    if v < 10 then return std_logic_vector(to_unsigned(48 + v, 8));   -- '0'..'9'
    else           return std_logic_vector(to_unsigned(55 + v, 8));   -- 'A'..'F'
    end if;
  end function;

  function f_digit (n : integer) return std_logic_vector is           -- 0..9 -> '0'..'9'
  begin
    return std_logic_vector(to_unsigned(48 + n, 8));
  end function;

  -- [RSA] plaintext from the PC
  signal sig_pin_ram    : type_pram;
  signal sig_pin_we     : std_logic := '0';
  signal sig_pin_waddr  : unsigned(const_pbits-1 downto 0) := (others => '0');
  signal sig_pin_wdata  : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_pin_raddr  : unsigned(const_pbits-1 downto 0) := (others => '0');
  signal sig_pin_rdata  : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_plain_trig : std_logic := '0';
  signal sig_plain_len  : unsigned(gen_addr_bits downto 0) := (others => '0');

  -- [RSA] encryptor
  signal sig_enc       : type_enc := e_idle;
  signal sig_enc_pos   : unsigned(gen_addr_bits downto 0) := (others => '0');  -- next plaintext byte
  signal sig_enc_out   : unsigned(gen_addr_bits downto 0) := (others => '0');  -- next hex char in rx_ram
  signal sig_enc_n     : unsigned(gen_addr_bits downto 0) := (others => '0');  -- bytes in this block
  signal sig_enc_k     : integer range 0 to RSA_WIDTH/4 - 1 := 0;
  signal sig_enc_m     : rsa_word := (others => '0');
  signal sig_enc_c     : rsa_word := (others => '0');
  signal sig_enc_fin   : std_logic;
  signal sig_enc_res   : rsa_word;

  -- [RSA] decryptor (inside the PC sender)
  signal sig_dec_base  : unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_dec_k     : integer range 0 to RSA_WIDTH/4 - 1 := 0;
  signal sig_dec_c     : rsa_word := (others => '0');
  signal sig_dec_stop  : std_logic := '0';
  signal sig_dec_fin   : std_logic;
  signal sig_dec_res   : rsa_word;

  -- [RSA CLOCK] fast clock and the start/done handshake
  signal sig_rsa_clk_raw, sig_rsa_fb : std_logic;
  signal sig_rsa_clk     : std_logic := '0';
  signal sig_rsa_locked  : std_logic;
  signal sig_rsa_rst_s1, sig_rsa_rst : std_logic := '1';         -- fast side: held until MMCM locks
  signal sig_enc_req, sig_dec_req    : std_logic := '0';         -- 12 MHz side: flips to start
  signal sig_enc_ack, sig_dec_ack    : std_logic := '0';         -- fast side: = req when finished
  signal sig_enc_ack_s1, sig_enc_ack_s2, sig_dec_ack_s1, sig_dec_ack_s2 : std_logic := '0';
  signal sig_enc_req_s1, sig_enc_req_s2, sig_enc_req_s3 : std_logic := '0';
  signal sig_dec_req_s1, sig_dec_req_s2, sig_dec_req_s3 : std_logic := '0';
  signal sig_enc_start, sig_dec_start : std_logic := '0';        -- fast side, one fast clock
  signal sig_enc_done, sig_dec_done   : std_logic;
  signal sig_out_text  : std_logic_vector(RSA_WIDTH-17 downto 0) := (others => '0');   -- one block's text
  signal sig_out_n     : unsigned(7 downto 0) := (others => '0');

  signal sig_plain_pend : std_logic := '0';   -- [RSA] a typed message waits to be encrypted
  signal sig_pin_ra     : unsigned(const_pbits-1 downto 0);   -- pin_ram read address (enc or reply)

  -- [PT/CT] requests from the PC and the board's own record of the last message
  constant const_cmd       : std_logic_vector(7 downto 0) := x"F6";   -- PC -> board: request
  constant const_reply_tag : std_logic_vector(7 downto 0) := x"F5";   -- board -> PC: reply
  constant const_c_pt      : std_logic_vector(7 downto 0) := x"50";   -- 'P'
  constant const_c_ct      : std_logic_vector(7 downto 0) := x"43";   -- 'C'
  constant const_d_sent    : std_logic_vector(7 downto 0) := x"53";   -- 'S'
  constant const_d_recv    : std_logic_vector(7 downto 0) := x"52";   -- 'R'
  constant const_d_none    : std_logic_vector(7 downto 0) := x"2D";   -- '-'
  signal sig_cmd_mode   : std_logic := '0';   -- the PC message being assembled is a request
  signal sig_cmd_byte   : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_cmd_code   : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_cmd_seen   : std_logic := '0';   -- flips for every request
  signal sig_cmd_ack    : std_logic := '0';   -- proc_send copy; differs while one is waiting
  signal sig_last_dir   : std_logic_vector(7 downto 0) := x"2D";        -- written by proc_link
  signal sig_last_ct_len: unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_last_pt_len: unsigned(gen_addr_bits downto 0) := (others => '0');
  signal sig_reply      : std_logic := '0';   -- proc_send is answering a request
  signal sig_reply_code : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_reply_dir  : std_logic_vector(7 downto 0) := (others => '0');
  signal sig_reply_dec  : std_logic := '0';   -- after the header, decrypt the held message
  signal sig_reply_src  : integer range 0 to 2 := 0;   -- 0 rx_ram (my CT), 1 tx_ram (their CT), 2 pin_ram (my PT)
  signal sig_reply_addr : unsigned(gen_addr_bits-1 downto 0) := (others => '0');

  -- [MODE] PT / CT mode switch, set by the GUI
  constant const_c_mpt  : std_logic_vector(7 downto 0) := x"70";   -- 'p': switch to PT mode
  constant const_c_mct  : std_logic_vector(7 downto 0) := x"63";   -- 'c': switch to CT mode
  signal sig_ct_mode    : std_logic := '1';   -- '1' = CT (encrypt/decrypt), '0' = PT (as is). Written by proc_send
  signal sig_last_ct    : std_logic := '1';   -- mode the last message was handled in (for View PT)

begin

port_from_gui_data_ind(0) <= sig_ind;

  port_from_gui_trig <= sig_from_trig;
  port_from_gui_len  <= std_logic_vector(sig_from_len);
  port_to_gui_busy   <= sig_busy;

  assert gen_addr_bits >= 12 report "gui_mailbox: RSA needs gen_addr_bits >= 12" severity failure;

  ---------------------------------------------------------------- read port routing
  -- pin reads one of three things through port_from_gui_data, picked by the link FSM:
  --   my message (rx_ram), their message to echo back (tx_ram), or the AUTH byte.
  -- While comparing, the link FSM borrows both RAM read addresses (pin is idle then).
  sig_comparing <= sig_link = l_cmp_addr or sig_link = l_cmp_wait or sig_link = l_cmp_chk;

  sig_rx_raddr <= sig_cmp_addr when sig_comparing else
                  std_logic_vector(sig_reply_addr) when sig_reply = '1' else      -- [PT/CT]
                  port_from_gui_addr;

  sig_tx_ra    <= sig_cmp_addr       when sig_comparing else
                  sig_tx_raddr       when sig_reply = '1' else                    -- [PT/CT]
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
  -- [RSA] the PC's plaintext goes into sig_pin_ram; proc_enc turns it into hex ciphertext
  -- in rx_ram and only then raises sig_gui_trig, which the link FSM sees exactly as before.
  -- [PT/CT] a message that starts with 0xF6 is a request, not chat: it never touches the
  -- buffer (so it cannot disturb a message being encrypted); its code byte goes to proc_send.
  proc_assemble : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_ce = '1' then
        sig_plain_trig <= '0';
        sig_pin_we     <= '0';
        if sig_rx_strobe = '1' then
          if sig_rx_byte = const_eot then
            if sig_cmd_mode = '1' then
              sig_cmd_code <= sig_cmd_byte;
              sig_cmd_seen <= not sig_cmd_seen;
              sig_cmd_mode <= '0';
            else
              sig_plain_len  <= sig_wr_cnt;
              sig_plain_trig <= '1';
            end if;
            sig_wr_cnt <= (others => '0');
          elsif sig_wr_cnt = 0 and sig_cmd_mode = '0' and sig_rx_byte = const_cmd then
            sig_cmd_mode <= '1';
          elsif sig_cmd_mode = '1' then
            sig_cmd_byte <= sig_rx_byte;
          elsif sig_wr_cnt < const_plain_max then          -- room left in the buffer
            sig_pin_waddr <= sig_wr_cnt(const_pbits-1 downto 0);
            sig_pin_wdata <= sig_rx_byte;
            sig_pin_we    <= '1';
            sig_wr_cnt    <= sig_wr_cnt + 1;
          end if;
        end if;
      end if;
    end if;
  end process;

  -- [PT/CT] a reply reads the plaintext buffer too (only while the encryptor is idle)
  sig_pin_ra <= resize(sig_reply_addr, const_pbits) when sig_reply = '1' else sig_pin_raddr;

  proc_pin_ram : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_pin_we = '1' then
        sig_pin_ram(to_integer(sig_pin_waddr)) <= sig_pin_wdata;
      end if;
      sig_pin_rdata <= sig_pin_ram(to_integer(sig_pin_ra));
    end if;
  end process;

  ---------------------------------------------------------------- [RSA CLOCK] fast clock
  gen_mmcm : if not gen_sim generate
    -- 12 MHz x 50 = 600 MHz VCO (same as pin's MMCMs), / gen_rsa_div
    inst_mmcm_rsa : MMCME2_BASE
      generic map ( CLKIN1_PERIOD    => 83.333,
                    CLKFBOUT_MULT_F  => 50.0,
                    DIVCLK_DIVIDE    => 1,
                    CLKOUT0_DIVIDE_F => gen_rsa_div )
      port map ( CLKIN1 => port_clk, CLKFBIN => sig_rsa_fb, RST => '0', PWRDWN => '0',
                 CLKOUT0 => sig_rsa_clk_raw, CLKFBOUT => sig_rsa_fb, LOCKED => sig_rsa_locked );
    inst_bufg_rsa : BUFG
      port map ( I => sig_rsa_clk_raw, O => sig_rsa_clk );
  end generate;

  gen_simclk : if gen_sim generate
    sig_rsa_clk    <= not sig_rsa_clk after (83.333 * gen_rsa_div / 100.0) * 1 ns;
    sig_rsa_locked <= '1';
  end generate;

  ---------------------------------------------------------------- [RSA] the two cores
  inst_rsa_enc : entity work.rsa_core(rtl)
    generic map (WIDTH => RSA_WIDTH, WORD_BITS => const_word_bits)
    port map (clk => sig_rsa_clk, rst => sig_rsa_rst, start => sig_enc_start,
              message_i => sig_enc_m, exponent => RSA_E, modulus_i => const_peer_n,
              result_o => sig_enc_res, busy => open, done => sig_enc_done);

  inst_rsa_dec : entity work.rsa_core(rtl)
    generic map (WIDTH => RSA_WIDTH, WORD_BITS => const_word_bits)
    port map (clk => sig_rsa_clk, rst => sig_rsa_rst, start => sig_dec_start,
              message_i => sig_dec_c, exponent => const_my_d, modulus_i => const_my_n,
              result_o => sig_dec_res, busy => open, done => sig_dec_done);

  -- fast side: catch a flipped req, pulse start; on done, copy req into ack
  proc_rsa_fast : process (sig_rsa_clk)
  begin
    if rising_edge(sig_rsa_clk) then
      sig_rsa_rst_s1 <= not sig_rsa_locked;
      sig_rsa_rst    <= sig_rsa_rst_s1;

      sig_enc_req_s1 <= sig_enc_req;  sig_enc_req_s2 <= sig_enc_req_s1;  sig_enc_req_s3 <= sig_enc_req_s2;
      sig_dec_req_s1 <= sig_dec_req;  sig_dec_req_s2 <= sig_dec_req_s1;  sig_dec_req_s3 <= sig_dec_req_s2;
      sig_enc_start  <= sig_enc_req_s2 xor sig_enc_req_s3;
      sig_dec_start  <= sig_dec_req_s2 xor sig_dec_req_s3;
      if sig_enc_done = '1' then sig_enc_ack <= sig_enc_req_s3; end if;
      if sig_dec_done = '1' then sig_dec_ack <= sig_dec_req_s3; end if;
    end if;
  end process;

  -- 12 MHz side: finished when the synced ack has caught up with req
  proc_rsa_slow : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_enc_ack_s1 <= sig_enc_ack;  sig_enc_ack_s2 <= sig_enc_ack_s1;
      sig_dec_ack_s1 <= sig_dec_ack;  sig_dec_ack_s2 <= sig_dec_ack_s1;
    end if;
  end process;
  sig_enc_fin <= '1' when sig_enc_ack_s2 = sig_enc_req else '0';
  sig_dec_fin <= '1' when sig_dec_ack_s2 = sig_dec_req else '0';

  ---------------------------------------------------------------- [RSA] encryptor
  -- plaintext (sig_pin_ram) -> 00|n|text bytes -> m^e mod peer_n -> RSA_WIDTH/4 hex chars into rx_ram
  proc_enc : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_ce = '1' then
        sig_gui_trig <= '0';
        sig_rx_we    <= '0';
        if sig_plain_trig = '1' then
          sig_plain_pend <= '1';
        end if;

        case sig_enc is

          when e_idle =>
            -- [PT/CT] wait while a reply is reading rx_ram / pin_ram
            if sig_plain_pend = '1' and sig_reply = '0' then
              sig_plain_pend <= '0';
              sig_enc_pos <= (others => '0');
              sig_enc_out <= (others => '0');
              if sig_plain_len = 0 then
                sig_enc <= e_done;                -- nothing typed: pass an empty message on
              elsif sig_ct_mode = '0' then
                sig_enc <= e_cp_addr;             -- [MODE] PT: copy the text into rx_ram as is
              else
                sig_enc <= e_blk;
              end if;
            end if;

          when e_blk =>                           -- start a block: m = n, then 30 byte shifts
            if sig_plain_len - sig_enc_pos >= const_blk_plain then
              sig_enc_n <= to_unsigned(const_blk_plain, sig_enc_n'length);
              sig_enc_m <= to_unsigned(const_blk_plain, RSA_WIDTH);
            else
              sig_enc_n <= sig_plain_len - sig_enc_pos;
              sig_enc_m <= resize(sig_plain_len - sig_enc_pos, RSA_WIDTH);
            end if;
            sig_enc_k <= 0;
            sig_enc   <= e_addr;

          when e_addr =>
            sig_pin_raddr <= resize(sig_enc_pos + sig_enc_k, const_pbits);
            sig_enc       <= e_wait;

          when e_wait =>
            sig_enc <= e_load;

          when e_load =>
            if sig_enc_k < sig_enc_n then
              sig_enc_m <= sig_enc_m(RSA_WIDTH-9 downto 0) & unsigned(sig_pin_rdata);
            else
              sig_enc_m <= sig_enc_m(RSA_WIDTH-9 downto 0) & x"00";
            end if;
            if sig_enc_k = const_blk_plain - 1 then
              sig_enc <= e_start;
            else
              sig_enc_k <= sig_enc_k + 1;
              sig_enc   <= e_addr;
            end if;

          when e_start =>                         -- hand m to the fast clock
            sig_enc_req <= not sig_enc_req;
            sig_enc     <= e_rsa;

          when e_rsa =>
            if sig_enc_fin = '1' then
              sig_enc_c <= sig_enc_res;
              sig_enc_k <= 0;
              sig_enc   <= e_hex;
            end if;

          when e_hex =>                           -- one hex char per tick, most significant first
            sig_rx_waddr <= std_logic_vector(sig_enc_out(gen_addr_bits-1 downto 0));
            sig_rx_wdata <= f_hex_ascii(sig_enc_c(RSA_WIDTH-1 downto RSA_WIDTH-4));
            sig_rx_we    <= '1';
            sig_enc_c    <= shift_left(sig_enc_c, 4);
            sig_enc_out  <= sig_enc_out + 1;
            if sig_enc_k = const_blk_hex - 1 then
              sig_enc_pos <= sig_enc_pos + sig_enc_n;
              if sig_enc_pos + sig_enc_n >= sig_plain_len then
                sig_enc <= e_done;
              else
                sig_enc <= e_blk;
              end if;
            else
              sig_enc_k <= sig_enc_k + 1;
            end if;

          -- [MODE] PT: copy plaintext byte by byte into rx_ram (1 clock RAM latency)
          when e_cp_addr =>
            sig_pin_raddr <= resize(sig_enc_pos, const_pbits);
            sig_enc       <= e_cp_wait;

          when e_cp_wait =>
            sig_enc <= e_cp_write;

          when e_cp_write =>
            sig_rx_waddr <= std_logic_vector(sig_enc_pos(gen_addr_bits-1 downto 0));
            sig_rx_wdata <= sig_pin_rdata;
            sig_rx_we    <= '1';
            sig_enc_out  <= sig_enc_pos + 1;
            if sig_enc_pos + 1 >= sig_plain_len then
              sig_enc <= e_done;
            else
              sig_enc_pos <= sig_enc_pos + 1;
              sig_enc     <= e_cp_addr;
            end if;

          when e_done =>                          -- hand the ciphertext to the link FSM
            sig_gui_len  <= sig_enc_out;
            sig_gui_trig <= '1';
            sig_enc      <= e_idle;

        end case;
      end if;
    end if;
  end process;

  -- RAM stays on the raw clock: sig_rx_we is held for const_ce_div clocks, so the same
  -- byte is simply written const_ce_div times to the same address, which is harmless.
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
  -- RAM on the raw clock so a short write enable from a fast domain is never missed.
  -- An AUTH byte is not stored (it would overwrite byte 0 of a held message);
  -- it only sets sig_last_auth.  Reads go through sig_tx_ra.
    ---------------------------------------------------------------- message TO the GUI
  -- pin's write enable is synced into this clock first. On its rising edge, data and address
  -- have been stable since one rx clock before we rose, and stay put until the next character,
  -- so they are latched cleanly and written from the latched copies.
  -- An AUTH byte is not stored (it would overwrite byte 0 of a held message);
  -- it only sets sig_last_auth.  Reads go through sig_tx_ra.
  proc_tx_ram : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_we_s1 <= port_to_gui_we;
      sig_we_s2 <= sig_we_s1;
      sig_we_s3 <= sig_we_s2;

      sig_wr_go <= '0';
      if sig_we_s2 = '1' and sig_we_s3 = '0' then
        sig_wdata_l <= port_to_gui_data;
        sig_waddr_l <= port_to_gui_addr;
        sig_wr_go   <= '1';
      end if;

      if sig_wr_go = '1' then
        if sig_wdata_l = const_auth then
          sig_last_auth <= '1';
        else
          sig_tx_ram(to_integer(unsigned(sig_waddr_l))) <= sig_wdata_l;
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

  ---------------------------------------------------------------- link handshake
  -- Every place a try fails also files a failure report (sig_dbg_*), which proc_send
  -- forwards to the PC as [F7 ...] as soon as it is free.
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
                sig_last_dir    <= const_d_sent;      -- [PT/CT] last message: mine
                sig_last_ct     <= sig_ct_mode;
                sig_last_ct_len <= sig_gui_len;
                sig_last_pt_len <= sig_plain_len;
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
                  -- report: echo had the wrong length
                  sig_dbg_reason <= const_r_length;
                  sig_dbg_try    <= f_digit(sig_tries);
                  sig_dbg_a      <= std_logic_vector(resize(v_len, 20));
                  sig_dbg_b      <= (others => '0');
                  sig_dbg_c      <= (others => '0');
                  sig_dbg_seen   <= not sig_dbg_seen;
                  sig_link       <= l_retry;
                end if;
              end if;
            elsif sig_timer = 0 then
              -- report: no echo came back
              sig_dbg_reason <= const_r_timeout;
              sig_dbg_try    <= f_digit(sig_tries);
              sig_dbg_a      <= (others => '0');
              sig_dbg_b      <= (others => '0');
              sig_dbg_c      <= (others => '0');
              sig_dbg_seen   <= not sig_dbg_seen;
              sig_link       <= l_retry;
            end if;

          -- compare echo (tx_ram) with my message (rx_ram), 1 clock RAM latency
          when l_cmp_addr =>
            sig_cmp_addr <= std_logic_vector(sig_cmp_idx(gen_addr_bits-1 downto 0));
            sig_link     <= l_cmp_wait;

          when l_cmp_wait =>
            sig_link <= l_cmp_chk;

          when l_cmp_chk =>
            if sig_rx_rdata /= sig_tx_rdata then
              -- report: first byte that differs, what I sent, what came back
              sig_dbg_reason <= const_r_mismatch;
              sig_dbg_try    <= f_digit(sig_tries);
              sig_dbg_a      <= std_logic_vector(resize(sig_cmp_idx, 20));
              sig_dbg_b      <= sig_rx_rdata;
              sig_dbg_c      <= sig_tx_rdata;
              sig_dbg_seen   <= not sig_dbg_seen;
              sig_link       <= l_retry;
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
              -- report: no AUTH came back
              sig_dbg_reason <= const_r_auth;
              sig_dbg_try    <= f_digit(sig_tries);
              sig_dbg_a      <= (others => '0');
              sig_dbg_b      <= (others => '0');
              sig_dbg_c      <= (others => '0');
              sig_dbg_seen   <= not sig_dbg_seen;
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
                sig_last_dir    <= const_d_recv;      -- [PT/CT] last message: theirs
                sig_last_ct     <= sig_ct_mode;
                sig_last_ct_len <= sig_their_len;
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
              -- report (receiver side): held message dropped, AUTH never came
              sig_dbg_reason <= const_r_hold;
              sig_dbg_try    <= f_digit(sig_echoes);
              sig_dbg_a      <= std_logic_vector(resize(sig_their_len, 20));
              sig_dbg_b      <= (others => '0');
              sig_dbg_c      <= (others => '0');
              sig_dbg_seen   <= not sig_dbg_seen;
              sig_link       <= l_idle;              -- AUTH never came: drop the message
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
  -- Started by the link FSM (sig_show_go), or, when nothing else is going on, by a waiting
  -- failure report (first) or stats snapshot. Sends the held message from tx_ram, one status
  -- byte, a failure report or a stats packet, then EOT.
  proc_send : process (port_clk)
  begin
    if rising_edge(port_clk) then
      if sig_ce = '1' then
        sig_tx_go <= '0';

        case sig_state is

          when s_idle =>
            if sig_show_go = '1' then
              sig_send_stat  <= sig_show_stat;
              sig_send_stats <= '0';
              sig_send_dbg   <= '0';
              sig_stat_byte  <= sig_show_byte;
              sig_send_idx   <= (others => '0');
              sig_busy       <= '1';
              if sig_show_stat = '1' then
                sig_send_len <= to_unsigned(1, sig_send_len'length);
                sig_state    <= s_load;       -- no RAM read for a status byte
              else
                -- [RSA] decrypt the held hex block by block and stream the plaintext
                sig_send_len <= sig_show_len;
                sig_dec_base <= (others => '0');
                sig_dec_stop <= '0';
                if sig_ct_mode = '0' and sig_show_len /= 0 then
                  sig_state    <= s_addr;         -- [MODE] PT: show the held bytes as they are
                elsif sig_show_len = 0 or sig_show_len mod const_blk_hex /= 0 then
                  sig_dec_stop <= '1';        -- not a whole number of blocks
                  sig_state    <= s_bad;
                else
                  sig_state    <= s_dec_blk;
                end if;
              end if;
            elsif sig_dbg_seen /= sig_dbg_ack and sig_link /= l_show then
              -- a failure report is waiting: send it
              -- (never start while the link FSM is in l_show, or its 1-clock show_go pulse would be missed)
              sig_dbg_ack     <= sig_dbg_seen;
              sig_dbgl_reason <= sig_dbg_reason;
              sig_dbgl_try    <= sig_dbg_try;
              sig_dbg_shift   <= sig_dbg_a & sig_dbg_b & sig_dbg_c;
              sig_send_stat   <= '0';
              sig_send_stats  <= '0';
              sig_send_dbg    <= '1';
              sig_send_idx    <= (others => '0');
              sig_send_len    <= to_unsigned(const_dbg_len, sig_send_len'length);
              sig_busy        <= '1';
              sig_state       <= s_load;
            elsif sig_cmd_seen /= sig_cmd_ack and sig_link = l_idle and sig_show_go = '0'
                  and sig_enc = e_idle and sig_plain_pend = '0' and sig_plain_trig = '0'
                  and sig_gui_pend = '0' and sig_gui_trig = '0' and sig_trig_tog = sig_trig_ack then
              -- [PT/CT] a request is waiting and nothing else is going on: answer it
              sig_cmd_ack    <= sig_cmd_seen;
              sig_reply      <= '1';
              sig_reply_code <= sig_cmd_code;
              sig_reply_dec  <= '0';
              sig_send_stat  <= '0';
              sig_send_stats <= '0';
              sig_send_dbg   <= '0';
              sig_send_idx   <= (others => '0');
              sig_send_len   <= to_unsigned(3, sig_send_len'length);   -- header only, unless below
              sig_busy       <= '1';
              sig_state      <= s_addr;
              if sig_cmd_code = const_c_mpt then         -- [MODE] switch to PT
                sig_ct_mode   <= '0';
                sig_reply_dir <= const_c_pt;
              elsif sig_cmd_code = const_c_mct then      -- [MODE] switch to CT
                sig_ct_mode   <= '1';
                sig_reply_dir <= const_c_ct;
              elsif (sig_cmd_code /= const_c_pt and sig_cmd_code /= const_c_ct) or sig_last_dir = const_d_none then
                sig_reply_dir <= const_d_none;
              else
                sig_reply_dir <= sig_last_dir;
                if sig_cmd_code = const_c_ct then
                  sig_send_len <= sig_last_ct_len + 3;
                  if sig_last_dir = const_d_sent then sig_reply_src <= 0; else sig_reply_src <= 1; end if;
                elsif sig_last_dir = const_d_sent then
                  sig_send_len  <= sig_last_pt_len + 3;
                  sig_reply_src <= 2;
                elsif sig_last_ct = '0' then      -- [MODE] received in PT mode: it is plaintext already
                  sig_send_len  <= sig_last_ct_len + 3;
                  sig_reply_src <= 1;
                else
                  sig_reply_dec <= '1';         -- their plaintext: decrypt the held hex again
                end if;
              end if;
            elsif sig_stats_seen /= sig_stats_ack and sig_link /= l_show then
              -- nothing else to send: send the stats packet.
              sig_stats_ack   <= sig_stats_seen;
              sig_stats_shift <= sig_stats_hold;
              sig_send_stat   <= '0';
              sig_send_stats  <= '1';
              sig_send_dbg    <= '0';
              sig_send_idx    <= (others => '0');
              sig_send_len    <= to_unsigned(const_stats_len, sig_send_len'length);
              sig_busy        <= '1';
              sig_state       <= s_load;
            end if;

          when s_addr =>
            sig_tx_raddr <= std_logic_vector(sig_send_idx(gen_addr_bits-1 downto 0));
            if sig_reply = '1' then                       -- [PT/CT] body starts after 3 header bytes
              sig_tx_raddr   <= std_logic_vector(resize(sig_send_idx - 3, gen_addr_bits));
              sig_reply_addr <= resize(sig_send_idx - 3, gen_addr_bits);
            end if;
            sig_state    <= s_wait_ram;

          when s_wait_ram =>
            sig_state <= s_load;

          when s_load =>
            if sig_send_stat = '1' then
              sig_tx_byte <= sig_stat_byte;
            elsif sig_send_dbg = '1' then
              if sig_send_idx = 0 then
                sig_tx_byte <= const_dbg_tag;
              elsif sig_send_idx = 1 then
                sig_tx_byte <= sig_dbgl_reason;
              elsif sig_send_idx = 2 then
                sig_tx_byte <= sig_dbgl_try;
              else
                sig_tx_byte   <= f_hex(sig_dbg_shift(35 downto 32));         -- top nibble first
                sig_dbg_shift <= sig_dbg_shift(31 downto 0) & "0000";
              end if;
            elsif sig_send_stats = '1' then
              if sig_send_idx = 0 then
                sig_tx_byte <= const_stats_tag;
              else
                sig_tx_byte     <= f_hex(sig_stats_shift(143 downto 140));     -- top nibble first
                sig_stats_shift <= sig_stats_shift(139 downto 0) & "0000";
              end if;
            elsif sig_reply = '1' then                    -- [PT/CT] [F5][code][dir][body]
              if sig_send_idx = 0 then
                sig_tx_byte <= const_reply_tag;
              elsif sig_send_idx = 1 then
                sig_tx_byte <= sig_reply_code;
              elsif sig_send_idx = 2 then
                sig_tx_byte <= sig_reply_dir;
              elsif sig_reply_src = 0 then
                sig_tx_byte <= sig_rx_rdata;
              elsif sig_reply_src = 1 then
                sig_tx_byte <= sig_tx_rdata;
              else
                sig_tx_byte <= sig_pin_rdata;
              end if;
            else
              sig_tx_byte <= sig_tx_rdata;
            end if;
            sig_tx_go <= '1';
            sig_state <= s_arm;

          when s_arm =>
            sig_state <= s_wait_tx;

          when s_wait_tx =>
            if sig_uart_busy = '0' then
              if sig_send_idx + 1 = sig_send_len then
                if sig_reply_dec = '1' then               -- [PT/CT] header sent, now decrypt
                  sig_reply_dec <= '0';
                  sig_send_len  <= sig_last_ct_len;
                  sig_dec_base  <= (others => '0');
                  sig_dec_stop  <= '0';
                  if sig_last_ct_len = 0 or sig_last_ct_len mod const_blk_hex /= 0 then
                    sig_dec_stop <= '1';
                    sig_state    <= s_bad;
                  else
                    sig_state    <= s_dec_blk;
                  end if;
                else
                  sig_state <= s_eot;
                end if;
              else
                sig_send_idx <= sig_send_idx + 1;
                sig_state    <= s_addr;
              end if;
            end if;

          -- [RSA] read one block's hex chars from tx_ram (1 clock RAM latency)
          when s_dec_blk =>
            sig_dec_c <= (others => '0');
            sig_dec_k <= 0;
            sig_state <= s_dec_addr;

          when s_dec_addr =>
            sig_tx_raddr <= std_logic_vector(resize(sig_dec_base + sig_dec_k, gen_addr_bits));
            sig_state    <= s_dec_wait;

          when s_dec_wait =>
            sig_state <= s_dec_load;

          when s_dec_load =>
            if not f_is_hex(sig_tx_rdata) then
              sig_state <= s_bad;
            else
              sig_dec_c <= sig_dec_c(RSA_WIDTH-5 downto 0) & f_hex_val(sig_tx_rdata);
              if sig_dec_k = const_blk_hex - 1 then
                sig_state <= s_dec_check;
              else
                sig_dec_k <= sig_dec_k + 1;
                sig_state <= s_dec_addr;
              end if;
            end if;

          when s_dec_check =>
            if sig_dec_c < const_my_n then
              sig_state <= s_dec_start;
            else
              sig_state <= s_bad;
            end if;

          when s_dec_start =>                     -- hand c to the fast clock
            sig_dec_req <= not sig_dec_req;
            sig_state   <= s_dec_rsa;

          when s_dec_rsa =>
            if sig_dec_fin = '1' then
              if sig_dec_res(RSA_WIDTH-1 downto RSA_WIDTH-8) = 0 and
                 sig_dec_res(RSA_WIDTH-9 downto RSA_WIDTH-16) /= 0 and
                 sig_dec_res(RSA_WIDTH-9 downto RSA_WIDTH-16) <= const_blk_plain then
                sig_out_text <= std_logic_vector(sig_dec_res(RSA_WIDTH-17 downto 0));
                sig_out_n    <= sig_dec_res(RSA_WIDTH-9 downto RSA_WIDTH-16);
                sig_state    <= s_out_load;
              else
                sig_state    <= s_bad;
              end if;
            end if;

          when s_bad =>                           -- wrong keys or corrupt block
            sig_out_text <= const_bad_text & std_logic_vector(to_unsigned(0, RSA_WIDTH - 16 - 88));
            sig_out_n    <= to_unsigned(11, 8);
            sig_state    <= s_out_load;

          -- stream the block's plaintext bytes to the PC
          when s_out_load =>
            sig_tx_byte  <= sig_out_text(RSA_WIDTH-17 downto RSA_WIDTH-24);
            sig_tx_go    <= '1';
            sig_out_text <= sig_out_text(RSA_WIDTH-25 downto 0) & x"00";
            sig_out_n    <= sig_out_n - 1;
            sig_state    <= s_out_arm;

          when s_out_arm =>
            sig_state <= s_out_wait;

          when s_out_wait =>
            if sig_uart_busy = '0' then
              if sig_out_n = 0 then
                sig_state <= s_next;
              else
                sig_state <= s_out_load;
              end if;
            end if;

          when s_next =>
            if sig_dec_stop = '1' or sig_dec_base + const_blk_hex >= sig_send_len then
              sig_state <= s_eot;
            else
              sig_dec_base <= sig_dec_base + const_blk_hex;
              sig_state    <= s_dec_blk;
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
              sig_reply <= '0';
              sig_state <= s_idle;
            end if;

        end case;
      end if;
    end if;
  end process;

  -- catch a new stats snapshot from pin's rx clock domain.
  -- port_stats changes on the same edge as port_stats_tog and then holds for 1 s,
  -- so it has been stable for 2+ clocks by the time the synced toggle edge shows up here.
  proc_stats_cap : process (port_clk)
  begin
    if rising_edge(port_clk) then
      sig_st_s1 <= port_stats_tog;
      sig_st_s2 <= sig_st_s1;
      sig_st_s3 <= sig_st_s2;
      if sig_st_s2 /= sig_st_s3 then
        sig_stats_hold <= port_stats;
        sig_stats_seen <= not sig_stats_seen;
      end if;
    end if;
  end process;

end arch;