# Optical Link – Mailbox, RSA & GUI Signal Reference

*Reference written 2026-12-04, from the 256-bit RSA build.*

## Overview

gui\_mailbox.vhd sits between the PC (UART, 76 923 baud) and pin.vhd. It buffers messages, runs the delivery handshake, and in CT mode encrypts and decrypts them with 256-bit RSA. pin.vhd only ever sees "a message of N bytes" in one direction and "write these bytes" in the other.

**Path of a message in CT mode**

1. The PC sends UTF-8 bytes + 0x04. The UART receiver stores them in the plaintext buffer (`sig_pin_ram`).
2. The encryptor cuts the text into 30-byte blocks, encrypts each with the other board's public key, and writes 64 hex characters per block into `sig_rx_ram`.
3. The link FSM tells pin to send it. In PT mode, step 2 is a plain byte copy instead.
4. The other board stores the hex in its `sig_tx_ram` and echoes it back. The sender compares it byte for byte.
5. A match → the sender sends AUTH (0xFD, sent as K29.7). The receiver echoes AUTH back and the sender's PC gets F8 (SENT).
6. On AUTH, the receiver decrypts block by block with its own private key and streams the text to its PC. In PT mode it streams the bytes as they are.

A bad or missing echo → resend (3 tries). No AUTH back → resend AUTH only (3 tries). If all 3 tries fail, wait 5 s and try 3 more, wait 10 s and try 3 more (three rounds in total, the course's backoff requirement). Then F9 (UNSUCCESSFUL). A receiver drops a held message if AUTH does not arrive within 2 s.

**Reserved bytes** (none can occur in UTF-8 text)

| Byte | Direction | Meaning |
| --- | --- | --- |
| 0x04 | both | End of message |
| 0xFD | link | AUTH |
| 0xF8 / 0xF9 | board → PC | Delivered / not delivered |
| 0xFA | board → PC | Stats packet: 36 hex chars (six 24-bit counters) |
| 0xF7 | board → PC | Failure report: reason, try, 9 hex chars |
| 0xF6 | PC → board | Request: P / C (view), p / c (switch mode) |
| 0xF5 | board → PC | Reply to a request |

## gui\_mailbox: generics, constants and ports

RAM names follow the UART's point of view: `rx_ram` holds what the PC sent (going out on the link), `tx_ram` holds what the link delivered (going to the PC).

| Generic / constant | Value | Meaning |
| --- | --- | --- |
| `gen_addr_bits` | 16 | Buffer size 2^16 = 65 536 bytes |
| `gen_timeout_ms` | 500 | Wait for an echo or AUTH before retrying |
| `gen_site_green` | from rsa\_keys | Which key pair this board owns |
| `gen_rsa_div` | 4.0 | RSA clock = 600 MHz / 4 = 150 MHz (3.0 failed timing) |
| `gen_sim` | false | true replaces the RSA MMCM with a simulated clock |
| `const_gui_slow`, `const_ce_div` | true, 12 | GUI logic runs on a 1-in-12 clock enable (1 MHz), UART 76 923 baud |
| `const_bit_clks`, `const_sample0`, `const_stop_at` | 13, 20, 124 | UART timing in GUI ticks: per bit, first data sample, stop bit |
| `const_eot` | 0x04 | End of message |
| `const_auth`, `const_st_sent`, `const_st_fail` | 0xFD, 0xF8, 0xF9 | AUTH, delivered, not delivered |
| `const_max_tries` | 3 | Tries per message, per AUTH, and echoes per held message |
| `const_tick_hz`, `const_timeout`, `const_hold_time` | 1 MHz, 500 ms, 2 s | Timer base, retry timeout, receiver hold time |
| `const_my_n`, `const_my_d`, `const_peer_n` | keys | Own modulus and private exponent; the other board's modulus |
| `const_blk_plain`, `const_blk_hex` | 30, 64 | Plaintext bytes per block; hex characters per encrypted block |
| `const_plain_max` | 30 720 | Longest message (fills `rx_ram` with hex) |
| `const_pbits` | 15 | Plaintext buffer address width (32 KB) |
| `const_word_bits` | 64 | Adder width inside the RSA multiplier |
| `const_bad_text` | "\[bad block\]" | Printed for a block that does not decrypt |
| `const_stats_tag`, `const_stats_len` | 0xFA, 37 | Stats packet tag and length |
| `const_dbg_tag`, `const_dbg_len` | 0xF7, 12 | Failure report tag and length |
| `const_r_timeout/length/mismatch/auth/hold` | 'T' 'L' 'M' 'A' 'H' | Failure reasons |
| `const_cmd`, `const_reply_tag` | 0xF6, 0xF5 | PC request and board reply tags |
| `const_c_pt`, `const_c_ct` | 'P', 'C' | View last message as plaintext / ciphertext |
| `const_c_mpt`, `const_c_mct` | 'p', 'c' | Switch to PT / CT mode |
| `const_d_sent`, `const_d_recv`, `const_d_none` | 'S', 'R', '-' | Last message was sent / received / none |

| Port | Dir | Meaning |
| --- | --- | --- |
| `port_clk` | in | 12 MHz |
| `port_rx`, `port_tx` | in / out | UART to and from the PC |
| `port_from_gui_trig` | out | Pulse: a message is ready for pin to send |
| `port_from_gui_len` | out | Its length in bytes |
| `port_from_gui_addr` / `port_from_gui_data` | in / out | pin reads byte N; data appears one clock later |
| `port_from_gui_data_ind` | out | Flips whenever the read address changes (debug) |
| `port_to_gui_addr`, `_data`, `_we` | in | pin writes a received byte |
| `port_to_gui_len`, `_trig` | in | pin: a received message of this length is complete |
| `port_to_gui_busy` | out | Mailbox is sending to the PC |
| `port_stats`, `port_stats_tog` | in | pin's statistics and its new-snapshot toggle |

## gui\_mailbox: signals by block

All signals are on `port_clk` (12 MHz) except the RSA fast side, which runs at 150 MHz. GUI logic advances only when `sig_ce` = '1'.

**Clock enable, UART and buffers**

| Signal | Meaning |
| --- | --- |
| `sig_ce`, `sig_ce_cnt` | 1-in-12 clock enable and its counter |
| `sig_rx_d1..d3` | UART input synchronizer |
| `sig_rx_cnt`, `sig_rx_shift`, `sig_rx_byte`, `sig_rx_strobe` | UART receive: tick counter, shift register, finished byte, 1-tick "byte ready" |
| `sig_tx_go`, `sig_tx_byte`, `sig_tx_buf`, `sig_uart_busy`, `sig_tx_idx`, `sig_tx_tick` | UART transmit: start, byte to send, latched copy, busy, bit index, tick counter |
| `sig_pin_ram` + `_we`, `_waddr`, `_wdata`, `_raddr`, `_rdata`, `sig_pin_ra` | Plaintext buffer (32 KB) from the PC and its ports; `sig_pin_ra` muxes encryptor and reply reads |
| `sig_wr_cnt` | Bytes received from the PC so far |
| `sig_plain_trig`, `sig_plain_len`, `sig_plain_pend` | A typed message is complete, its length, and "waiting to be encrypted" |
| `sig_rx_ram` + `sig_rx_we`, `_waddr`, `_wdata`, `sig_rx_raddr`, `sig_rx_rdata` | Outgoing buffer (64 KB): ciphertext (CT) or plain copy (PT) |
| `sig_gui_trig`, `sig_gui_len` | Outgoing message ready for the link FSM, and its length |
| `sig_tx_ram`, `sig_tx_ra`, `sig_tx_raddr`, `sig_tx_rdata` | Incoming buffer (64 KB) and its read port; `sig_tx_ra` muxes compare, reply, echo and sender reads |
| `sig_we_s1..s3`, `sig_wdata_l`, `sig_waddr_l`, `sig_wr_go` | Safe hand-off of pin's write enable: synced, then data and address latched and written |
| `sig_trig_s1..s3`, `sig_trig_tog`, `sig_trig_ack` | Catches pin's end-of-message pulse; tog ≠ ack means a message is waiting |
| `sig_last_auth` | The last byte pin wrote was AUTH (not stored in the RAM) |
| `sig_prev_addr`, `sig_ind` | Drive `port_from_gui_data_ind` |

**Link handshake**

| Signal | Meaning |
| --- | --- |
| `sig_link` | Link FSM state (see processes) |
| `sig_src` | What pin reads: my message, their message (echo), or AUTH |
| `sig_from_trig`, `sig_from_len` | Tell pin to send N bytes |
| `sig_my_len`, `sig_their_len` | Length I sent; length I am holding |
| `sig_gui_pend` | PC message waiting for the link to be idle |
| `sig_tries`, `sig_echoes` | Tries used; echoes sent for the held message |
| `sig_timer` | Countdown for timeouts and the hold time |
| `sig_cmp_idx`, `sig_cmp_addr`, `sig_comparing` | Echo comparison index, RAM address, and "comparing now" |
| `sig_show_go`, `sig_show_stat`, `sig_show_byte`, `sig_show_len` | Job for the PC sender: send a status byte, or the held message of this length |

**PC sender, reports and stats**

| Signal | Meaning |
| --- | --- |
| `sig_state`, `sig_busy` | PC sender FSM state and busy flag |
| `sig_send_len`, `sig_send_idx` | Bytes in this packet and the current one |
| `sig_send_stat`, `sig_stat_byte` | Sending a 1-byte status, and which |
| `sig_dbg_reason`, `_try`, `_a`, `_b`, `_c`, `sig_dbg_seen` | Failure report filed by the link FSM; `seen` flips per report |
| `sig_dbg_ack`, `sig_dbgl_reason`, `sig_dbgl_try`, `sig_dbg_shift`, `sig_send_dbg` | Sender's copy of the report while sending it |
| `sig_st_s1..s3`, `sig_stats_hold`, `sig_stats_seen` | Stats toggle synced from pin, snapshot held, new-snapshot flag |
| `sig_stats_ack`, `sig_stats_shift`, `sig_send_stats` | Sender's copy while sending a stats packet |

**Requests and mode**

| Signal | Meaning |
| --- | --- |
| `sig_cmd_mode`, `sig_cmd_byte`, `sig_cmd_code`, `sig_cmd_seen`, `sig_cmd_ack` | A PC message starting 0xF6 is a request: its code, and a toggle pair marking it pending |
| `sig_ct_mode` | '1' = CT (encrypt and decrypt), '0' = PT; power-up CT |
| `sig_last_ct` | Mode the last message was handled in |
| `sig_last_dir`, `sig_last_ct_len`, `sig_last_pt_len` | Last message: sent or received, link length, plaintext length |
| `sig_reply`, `sig_reply_code`, `sig_reply_dir`, `sig_reply_dec`, `sig_reply_src`, `sig_reply_addr` | Reply in progress: header fields, "decrypt the body", source RAM, read address |

**RSA**

| Signal | Meaning |
| --- | --- |
| `sig_enc`, `sig_enc_pos`, `sig_enc_out`, `sig_enc_n`, `sig_enc_k` | Encryptor state, next plaintext byte, next hex slot, bytes in this block, byte/hex counter |
| `sig_enc_m`, `sig_enc_c`, `sig_enc_res` | Block being built (00 \| n \| 30 bytes), ciphertext being written as hex, core result |
| `sig_dec_base`, `sig_dec_k`, `sig_dec_c`, `sig_dec_stop`, `sig_dec_res` | Decryptor: block start, hex counter, ciphertext being assembled, stop after this block, core result |
| `sig_out_text`, `sig_out_n` | Decrypted block bytes and how many remain to print |
| `sig_rsa_clk_raw`, `sig_rsa_clk`, `sig_rsa_fb`, `sig_rsa_locked` | 150 MHz RSA clock from its own MMCM |
| `sig_rsa_rst_s1`, `sig_rsa_rst` | Holds the cores in reset until that MMCM locks |
| `sig_enc_req`, `sig_dec_req` (+ `_s1..s3`) | 12 MHz side flips req to start; synced on the fast side |
| `sig_enc_start`, `sig_dec_start` | One-fast-clock start pulse to each core |
| `sig_enc_ack`, `sig_dec_ack` (+ `_s1/s2`) | Fast side copies req when done; synced back |
| `sig_enc_fin`, `sig_dec_fin` | Synced ack = req: the core has finished |
| `sig_enc_done`, `sig_dec_done` | Core done pulses (fast side) |

## gui\_mailbox: processes and functions

Each process owns its own signals; they talk through toggles, pending flags and the busy flag, never by writing each other's signals.

| Process | What it does |
| --- | --- |
| `proc_ce` | Makes the 1-in-12 clock enable |
| `proc_rx_sync` | 3-flop synchronizer on the UART input |
| `proc_uart_rx` | Finds the start bit, samples 8 data bits mid-bit, checks the stop bit, pulses `sig_rx_strobe` |
| `proc_uart_tx` | Sends `sig_tx_byte`: start bit, 8 bits LSB first, stop bit |
| `proc_assemble` | Bytes from the PC into the plaintext buffer; 0x04 ends a message. A message starting 0xF6 is a request: only its code byte is kept |
| `proc_pin_ram` | Plaintext RAM write and read |
| `gen_mmcm` / `gen_simclk` | 150 MHz RSA clock from an MMCM + BUFG, or a simulated clock |
| `inst_rsa_enc`, `inst_rsa_dec` | Two `rsa_core` instances: m^65537 mod peer\_n and c^d mod my\_n |
| `proc_rsa_fast` | Fast side of the handshake: syncs req, pulses start, copies req into ack when the core is done; holds reset until lock |
| `proc_rsa_slow` | Syncs both acks back to 12 MHz |
| `proc_enc` | Encryptor FSM. CT: per 30-byte block, builds m = 00 \| n \| bytes, starts the core, writes 64 hex chars to `rx_ram`. PT: copies bytes as they are. Then raises `sig_gui_trig` |
| `proc_rx_ram` | Outgoing RAM; also flips `sig_ind` when pin's read address moves |
| `proc_tx_ram` | Incoming RAM. Syncs pin's write enable, latches data and address, writes; an AUTH byte only sets `sig_last_auth` |
| `proc_trig_cap` | Turns pin's end-of-message pulse into a toggle |
| `proc_link` | Delivery handshake FSM (below) |
| `proc_send` | PC sender FSM: status byte, failure report, request reply, stats packet, or the held message (decrypted in CT, as is in PT) |
| `proc_stats_cap` | Syncs pin's stats toggle and holds the snapshot |

**Link FSM states** (`proc_link`)

| State | Side | Job |
| --- | --- | --- |
| `l_idle` | both | Received message → echo it, go to `l_hold`. PC message → send it, go to `l_wait_echo` |
| `l_wait_echo` | sender | Echo of the right length → compare; wrong length or timeout → report, retry |
| `l_cmp_addr`, `l_cmp_wait`, `l_cmp_chk` | sender | Compare echo with original byte by byte; mismatch → report, retry; all match → send AUTH |
| `l_retry` | sender | Resend; after 3 tries go to `l_backoff`, or give up with F9 after the third round |
| `l_backoff` | sender | Wait 5 s (after round 1) or 10 s (after round 2) on a shared countdown, then start the next round of 3 tries |
| `l_wait_auth` | sender | AUTH back → F8; timeout → resend AUTH (3 tries) |
| `l_hold` | receiver | AUTH → echo AUTH, show the message; resent message → echo again (max 3); 2 s → drop, report 'H' |
| `l_show` | both | Hand the job to `proc_send` when it is free |

**PC sender states** (`proc_send`): `s_idle` picks the job · `s_addr`, `s_wait_ram`, `s_load`, `s_arm`, `s_wait_tx` send bytes from a RAM or a header · `s_dec_blk` → `s_dec_addr` → `s_dec_wait` → `s_dec_load` read 64 hex chars · `s_dec_check` rejects c ≥ n · `s_dec_start`, `s_dec_rsa` decrypt · `s_bad` substitutes "\[bad block\]" · `s_out_load`, `s_out_arm`, `s_out_wait` print the block · `s_next` next block · `s_eot`, `s_eot_arm`, `s_eot_wait` send 0x04.

**Encryptor states** (`proc_enc`): `e_idle` · `e_blk` start a block · `e_addr`, `e_wait`, `e_load` shift in 30 bytes · `e_start`, `e_rsa` encrypt · `e_hex` write 64 hex chars · `e_cp_addr`, `e_cp_wait`, `e_cp_write` PT copy · `e_done` hand to the link FSM.

**Functions**

| Function | Returns |
| --- | --- |
| `f_ce_div(slow)` | 12 or 1: the clock-enable divider |
| `f_pick(g, a, b)` | Key a if this is the green board, else b |
| `f_hex_ascii(n)` / `f_hex(n)` | ASCII '0'–'9', 'A'–'F' for a 4-bit value |
| `f_is_hex(b)` | True if the byte is '0'–'9' or 'A'–'F' |
| `f_hex_val(b)` | 4-bit value of a hex character |
| `f_digit(n)` | ASCII digit for a try number |

## rsa\_core, rsa\_modmul and rsa\_keys

One 256-bit RSA operation is result = base^exponent mod n, built from about 4 000-clock modular multiplications. At 150 MHz a decryption (256-bit private exponent) takes about 10 ms per 30-byte block; an encryption (e = 65537) about 0.5 ms. This is textbook RSA with 256-bit keys, for teaching only: it is not secure.

**rsa\_modmul** — product = a × b mod n, one bit of b per step, most significant first (double, reduce, then add a and reduce if the bit is 1). A single 64-bit adder works through each 320-bit number one word at a time.

| Signal / constant | Meaning |
| --- | --- |
| `WIDTH`, `WORD_BITS` | Operand width (256) and adder width (64) |
| `WORDS`, `PAD` | Words per operand (5) and padded width (320 bits, room for the carry) |
| `state` | idle, double\_init, add\_init, add\_words, reduce\_init, reduce\_words, choose\_result, next\_bit |
| `a_reg`, `n_reg`, `b_reg` | Copies of a, n, and b (b shifts left one bit per step) |
| `acc` | Running result; `product` output |
| `work_reg`, `operand`, `saved` | Number being added to, number being added or subtracted, value before the trial subtraction |
| `word_count`, `bit_count` | Word within an add or subtract; bit of b |
| `carry` | Carry between words (starts at 1 for subtraction, two's complement) |
| `after_add` | The add for this bit is already done |
| `word_rhs`, `word_sum` | Adder input (inverted for subtraction) and 65-bit sum |
| `done_reg` | 1-clock done pulse |

In `choose_result`, a final carry of 1 means no borrow, so the subtracted value is kept; otherwise `saved` is. This keeps acc below n after every step.

**rsa\_core** — square-and-multiply over the exponent, left to right.

| Signal | Meaning |
| --- | --- |
| `state` | idle, scan, square\_start, square\_wait, multiply\_start, multiply\_wait, advance\_bit, finish |
| `base_reg`, `exp_reg`, `mod_reg` | Message, exponent (shifts left), modulus |
| `result_reg` | Running result, starts at 1; `result_o` output |
| `bits_left` | Exponent bits not yet processed |
| `mul_start`, `mul_b`, `mul_product`, `mul_done` | Multiplier handshake: start, second operand (result for a square, base for a multiply), product, done |
| `done_reg` | 1-clock done pulse |

`scan` skips leading zero bits. For each remaining bit: square; if the bit is 1, multiply by the base.

**rsa\_keys** (package, same file on both boards)

| Name | Meaning |
| --- | --- |
| `const_site_green` | true on the green board's build, false on the blue board's |
| `RSA_WIDTH`, `rsa_word` | 256 and the matching unsigned type |
| `RSA_E` | Public exponent 65537 for both boards |
| `RSA_GREEN_N`, `RSA_GREEN_D` | Green board's modulus and private exponent |
| `RSA_BLUE_N`, `RSA_BLUE_D` | Blue board's modulus and private exponent |

Each board encrypts with the other board's n and decrypts with its own d. Builds with the same `const_site_green` on both boards print "\[bad block\]".

## gui\_chat.m: variables and functions

The GUI is one polling loop: every 20 ms it sends anything queued, reads the serial port, splits the input at 0x04, and routes each packet by its first byte. One copy runs per board (COM7 and COM6).

| Variable | Meaning |
| --- | --- |
| `slow`, `baud` | Must match `const_gui_slow`: 76 923 baud |
| `EOT`, `ST_SENT`, `ST_FAIL`, `ST_STATS`, `ST_DBG`, `ST_REPLY`, `CMD` | 0x04, F8, F9, FA, F7, F5, F6 |
| `SEND_TIMEOUT` | 45 s safety net if the board never answers (raised from 20 s so it outlasts the 5 s + 10 s retry backoff) |
| `h.port` | Serial port object |
| `h.rxbuf` | Bytes received but not yet ended by 0x04 |
| `h.sending`, `h.sendTimer`, `h.tagIdx`, `h.lastLen` | Message in flight, its timer, its log line, its length |
| `h.tot` | Running totals of code and disparity errors |
| `h.ctmode` | Mode the board last confirmed (CT at startup) |
| `h.senddat`, `h.askpt`, `h.askct`, `h.askmode`, `h.closefig` | Button flags, handled by the loop |
| `h.log`, `h.in`, `h.send`, `h.status`, `h.stats` | Chat log, input box, Send button, status line, stats line |
| `h.modeb`, `h.ptb`, `h.ctb` | Mode toggle, View PT, View CT buttons |

| Function | What it does |
| --- | --- |
| `closefig`, `sendbut`, `ptbut`, `ctbut`, `modebut` | Button callbacks: set a flag only |
| `addtext(str)` | Appends lines to the log and scrolls down |
| `settag(tag)` | Adds \[SENT\] or \[UNSUCCESSFUL\] to the message's log line |
| `setsending(on)` | Starts or ends "Sending...": disables Send, starts the timer |
| `showchar(v)` | A byte as 'c' if printable |
| `showdbg(b)` | Decodes an F7 failure report (currently returns at once: reports hidden) |
| `showreply(b)` | F5 reply: a mode confirmation updates the mode button; a view reply opens a window with the text or the hex blocks |
| `showstats(b)` | Decodes the FA packet; shows counts, comma ratio and error totals; green / orange / red |

At startup the GUI sends \[F6\]\['c'\]\[04\], so the board is always in CT mode when the window opens.
