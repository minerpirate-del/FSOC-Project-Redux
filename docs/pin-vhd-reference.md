# Optical Link – pin.vhd Signal & Process Reference

*Reference written 2026-12-04, from the 256-bit RSA build.*

## Overview

pin.vhd is the top level of each board: it turns bytes from the mailbox into a 7.5 Mbps 8b/10b light signal, and turns the received light signal back into bytes for the mailbox. It also recovers the other board's clock from the data, counts link statistics, and resets itself when the link is lost.

The line runs at 7.5 Mbit/s. With 10 line bits per byte, that is 750 kB/s of payload. Idle time is filled with K28.5 commas so the receiver always has edges to lock onto.

| Clock | Frequency | Source | Used by |
| --- | --- | --- | --- |
| `port_clk` | 12 MHz | Cmod A7 oscillator | Mailbox, UART, watchdog, MMCM inputs |
| `sig_fastclk` | 7.5 MHz | TX MMCM, CLKOUT0 (600 MHz VCO / 80) | Encoder, serializer, transmit FSM |
| `sig_psclk` | 100 MHz | TX MMCM, CLKOUT1 (600 MHz / 6) | Phase stepper of the RX MMCM |
| `sig_fastclk_rx` = `sig_align_clk` | 7.5 MHz, phase moves | RX MMCM with fine phase shift | IDDR sampler, CDR, deserializer, decoder, stats |

The RX clock has the same frequency as the TX clock of the other board but no fixed phase. The phase loop slides it in \~30 ps steps until its falling edge sits in the middle of each received bit. Every crossing between these clocks goes through a 2–3 flip-flop synchronizer or a toggle handshake.

*Diagram: The RX clock is steered by the bits it samples (pin.vhd data path · transmit, receive, clock recovery)*

## Generics, constants and ports

The generics set both MMCMs to 12 MHz × 50 / 80 = 7.5 MHz. Changing the bit rate means changing `gen_out_div` and `gen_out_div_rx` together (40 gives 15 MHz).

| Name | Value | Meaning |
| --- | --- | --- |
| `gen_clk_mult`, `gen_clk_mult_rx` | 50.0 | MMCM multiplier: 12 MHz × 50 = 600 MHz VCO |
| `gen_clk_div`, `gen_clk_div_rx` | 1 | MMCM input divider |
| `gen_out_div`, `gen_out_div_rx` | 80.0 | VCO divider for the bit clock: 600 / 80 = 7.5 MHz |
| `gen_clkin_period`, `gen_clkin_period_rx` | 83.333 ns | Input clock period (12 MHz) |
| `const_rx_hz` | 7 500 000 | RX clock in Hz, computed from the generics; sets the 2 s stats window |
| `const_period_ns` | 133.3 ns | One bit period; input to `f_we_target` |
| `const_we_target` | from `f_we_target` | Old write-enable length target (no longer used) |
| `const_vote_limit` | 4 | Net early/late votes before the phase loop asks for a move |
| `const_steps_per_vote` | 8 | MMCM fine steps per move (8 × \~30 ps ≈ 240 ps) |
| `const_ps_flip` | '0' | Reverses the phase-step direction if the loop locks the wrong way |
| `const_comma_k28_5` | x"BC" | Idle character, sent with K = 1 |
| `const_char_d` | x"64" | Leftover test character ('d'), unused |
| `const_addr_bits` | 16 | Mailbox address width (64 KB buffers); must match the mailbox |

| Port | Dir | Connects to | Meaning |
| --- | --- | --- | --- |
| `port_clk` | in | 12 MHz oscillator | Main clock |
| `port_reset` | in | Button | Active-high reset; combined with the watchdog into `sig_rst` |
| `port_data_out_ser` | out | Laser driver base network | Serial 8b/10b bit stream |
| `port_data_in_des` | in | Receiver output via Rpin | Received bit stream (inverted by the receiver) |
| `port_rx`, `port_tx` | in / out | USB UART | PC link, passed straight to the mailbox |
| `port_dbg_later`, `port_dbg_earlier` | out | DIP 7, DIP 40 | Toggle on every phase-loop request, for the scope |
| `port_led_locked` | out | LD1 | On once the transmitter has sent at least one message |
| `port_led_locked_rx` | out | LD2 | On once the receiver has seen at least one message |

## Transmit path signals

The transmitter sends one 10-bit character every 10 TX clocks: a comma when idle, otherwise the next mailbox byte. All signals here are on `sig_fastclk` unless noted.

| Signal | Meaning |
| --- | --- |
| `sig_mmcm_out`, `sig_fastclk` | Raw TX MMCM output and its BUFG copy; only `sig_fastclk` clocks logic |
| `sig_clkfb`, `sig_clkfb_bufg` | TX MMCM feedback loop (through a BUFG) |
| `sig_locked` | TX MMCM locked (LED use commented out) |
| `sig_psclk_raw`, `sig_psclk` | 100 MHz clock for the RX phase stepper, raw and buffered |
| `sig_reset_n` | `NOT sig_rst`; active-low reset for `ser` and `deserializer` |
| `sig_from_trig` | Mailbox pulse (12 MHz domain): a message is ready to send |
| `sig_from_trigfalling1/2`, `sig_from_trigfalling` | Synchronizer for `sig_from_trig`; the last is a 1-clock pulse on its falling edge |
| `sig_from_len` | Number of bytes to send (from the mailbox) |
| `sig_from_addr` | Address of the next byte to read from the mailbox; reset to 0 while idle |
| `sig_from_data` | Byte at `sig_from_addr` (mailbox output) |
| `sig_from_gui_data_ind` | Mailbox debug output that flips whenever the read address changes |
| `sig_idlestate_tx` | '1' = send commas; '0' = sending a message. Cleared by the trigger, set when `sig_from_addr` = `sig_from_len` |
| `sig_tx_sent_data` | '1' when this character came from the mailbox, so the address must advance |
| `sig_enc_datain`, `sig_enc_k` | Byte and K flag into the encoder; K = 1 for K28.5 commas and for AUTH (0xFD → K29.7) |
| `sig_enc_ena` | Encoder clock enable, one pulse per character |
| `sig_enc_dataout`, `sig_dataout_enc` | 10-bit encoder output and its copy |
| `sig_data_in_ser` | 10-bit word loaded into the serializer at state s8 |
| `sig_valid_in_ser` | Active-low load strobe into `ser` |
| `sig_ready_ser`, `sig_valid_out_ser` | Serializer status outputs (not used by the FSM) |
| `sig_data_out_ser` | Serial bit, driven to `port_data_out_ser` |
| `fsm_ser` | Transmit FSM, states s0–s9 (s10 unused); one state per bit time |
| `sig_tx_seen` | Latches '1' the first time the transmitter leaves idle (LD1) |
| `sig_enc_dataout_sister`, `sig_seq_idx` | Leftovers from an earlier version, unused |

## Receive path signals

The receiver samples each bit twice (at its edge and its middle), steers the RX clock until the edge sample sits on transitions, then frames 10-bit characters on the K28.5 comma and decodes them.

**Clock recovery** (RX clock domain unless noted)

| Signal | Meaning |
| --- | --- |
| `sig_mmcm_out_rx`, `sig_fastclk_rx` | Raw RX MMCM output and its BUFG copy |
| `sig_align_clk` | Equal to `sig_fastclk_rx`; the name the deserializer logic uses |
| `sig_clkfb_rx`, `sig_clkfb_bufg_rx` | RX MMCM feedback loop |
| `sig_locked_rx` | RX MMCM locked |
| `sig_alignclock_early_meta` | IDDR Q1: input sampled on the rising edge (bit boundary) |
| `sig_alignclock_late_meta` | IDDR Q2: input sampled on the falling edge (mid-bit) |
| `sig_rx_edge` | Registered edge sample |
| `sig_rx_data` | Registered mid-bit sample: the received bit |
| `sig_rx_data_prev` | Previous received bit, to spot transitions |
| `sig_vote` | Early/late score, −64 to +64; a move is requested at ±4 |
| `sig_req_later_tog`, `sig_req_earlier_tog` | Flip once per move request (also on DIP 7 / 40) |
| `sig_later_s1..s3`, `sig_earlier_s1..s3` | Requests synchronized into the 100 MHz `sig_psclk` domain |
| `sig_locked_rx_s1/s2` | `sig_locked_rx` synchronized to `sig_psclk` |
| `sig_ps_pending` | Fine steps still owed (+ later, − earlier), capped at ±64 |
| `sig_ps_en`, `sig_ps_incdec`, `sig_ps_done`, `sig_ps_busy` | MMCM phase-shift handshake: request, direction, done, step in progress |
| `sig_alignclock_early/late`, `sig_alignclockprev_early/late`, `sig_aligncounter` | Old oversampling alignment logic; still clocked, output no longer used |

**Framing and decoding** (`sig_align_clk`)

| Signal | Meaning |
| --- | --- |
| `sig_invert_rx` | '1': the receiver circuit inverts the signal (light = low), so the bit is flipped back |
| `port_data_in_des_simulation` | `sig_rx_data XOR sig_invert_rx`: the corrected bit into the deserializer |
| `sig_current_des` | Shift register of the last 10 received bits, used to spot commas |
| `sig_startingvalues` | Set by the first K28.5 seen; the comma and idle logic only runs after it |
| `sig_comma_ind` | '1' while `sig_current_des` holds a K28.5 (either disparity) |
| `sig_valid_in_descounter` | Counts 8 clocks after a comma, then raises `sig_valid_in_des`, so framing lines up with the comma |
| `sig_valid_in_des` | Lets the deserializer start emitting 10-bit words |
| `sig_reset_n_des` | 1-clock soft reset of the deserializer, pulsed on a resync |
| `sig_data_out_des`, `sig_valid_out_des` | 10-bit word from the deserializer and its strobe |
| `fsm_des` | Receive FSM, states s0–s9 on the falling edge; one character per 10 clocks |
| `sig_dec_datain`, `sig_dec_ena` | Word and enable into the 8b/10b decoder |
| `sig_dec_dataout` | Decoded byte |
| `sig_ko` | K flag from the decoder (comma or AUTH) |
| `sig_code_err` | Decoder: the 10-bit word is not a valid 8b/10b code |
| `sig_disp_err` | Decoder: running-disparity rule broken |
| `sig_idlestate_rx` | '1' while commas arrive (checked at s1, including ±1-bit-shifted commas); '0' during a message |
| `sig_idlestate_rxrising1/2`, `sig_idlestate_rxrising` | Rising-edge detector: one pulse when a message ends |
| `sig_err_run` | Consecutive code errors, 0–3 |
| `sig_resync` | 1-clock pulse after 4 code or disparity errors in a row: drop framing and hunt for a comma again |
| `sig_rx_seen` | Latches '1' the first time the receiver leaves idle (LD2) |
| `sig_dec_ko`, `sig_dec_code_err`, `sig_dec_disp_err` | Declared, unused (the `sig_ko` / `sig_code_err` copies are the live ones) |

## Mailbox interface, statistics and watchdog signals

Received bytes go to the mailbox as data + address + write enable. The mailbox re-synchronizes the write enable into its 12 MHz clock before latching data and address.

**To the mailbox** (`sig_align_clk`, falling edge)

| Signal | Meaning |
| --- | --- |
| `sig_to_data` | Decoded byte, set at s1 |
| `sig_to_addr` | Write address; +1 per message byte at s1, reset to all ones when a message ends |
| `sig_to_we` | Write enable, raised at s2 (one clock after data and address), held \~150 ns |
| `sig_to_wecounter` | Times the `sig_to_we` pulse |
| `sig_to_len` | Message length (`sig_to_addr` + 1), set when the message ends |
| `sig_to_trig` | \~150 ns pulse (rising-edge process): a whole message is in the mailbox |
| `sig_to_trigcounter` | Times the `sig_to_trig` pulse |
| `sig_to_busy` | Mailbox busy output; not used by pin |

**Link statistics** (`sig_align_clk`; one snapshot every 2 s)

| Signal | Meaning |
| --- | --- |
| `sig_st_gate` | Counts RX clocks up to 2 × `const_rx_hz` − 1, then snapshots |
| `sig_st_chars` | Characters decoded (one per s2) |
| `sig_st_commas` | Rising edges of `sig_comma_ind` |
| `sig_st_code` | Characters with a code error |
| `sig_st_disp` | Characters with a disparity error |
| `sig_st_msgs` | Messages ended (`sig_idlestate_rxrising` pulses, real or junk) |
| `sig_st_steps` | Phase-loop move requests, either direction |
| `sig_stats` | The six 24-bit counters packed into 144 bits, held for the mailbox |
| `sig_stats_tog` | Flips at every snapshot; the mailbox syncs it to know new stats are ready |
| `sig_comma_prev`, `sig_later_prev`, `sig_earlier_prev` | Previous values, for edge detection |

**Watchdog** (`port_clk`, added in the watchdog build)

| Signal | Meaning |
| --- | --- |
| `sig_lock_bad` | Set at each snapshot when no characters arrived or more than 1 in 4 had code or disparity errors |
| `sig_wd_s1..s3` | `sig_stats_tog` synchronized into `port_clk` |
| `sig_wd_bad_cnt` | Bad windows in a row (0–3); 2 triggers a reset |
| `sig_wd_idle` | `port_clk` cycles since the last snapshot; 60 000 000 (5 s) triggers a reset |
| `sig_wd_hold` | Reset pulse remaining, 12 000 cycles = 1 ms |
| `sig_rst` | `port_reset` OR watchdog pulse; replaces `port_reset` throughout the body |

**Debug and leftovers**

`sig_comma_count`, `sig_comma_countcounter` and `sig_comma_display` belong to an old commas-per-window counter. Its process only runs while reset is held, so it never counts; the stats block replaced it and it can be deleted.

## Processes, instances and functions

Listed in the order data flows: clocks, transmit, receive, then housekeeping. Unnamed processes are given a descriptive name in brackets.

**Instances**

| Instance | Primitive / entity | Job |
| --- | --- | --- |
| `inst_mmcm` | MMCME2\_BASE | 7.5 MHz TX clock (CLKOUT0) and 100 MHz phase-step clock (CLKOUT1) from 12 MHz |
| `inst_mmcm_rx` | MMCME2\_ADV | 7.5 MHz RX clock with fine phase shift (PSCLK/PSEN/PSINCDEC/PSDONE), one step = 1/56 of a VCO period ≈ 30 ps |
| `inst_bufg_*` (5) | BUFG | Put each MMCM output and feedback on a global clock network |
| `iddr_inst` | IDDR, SAME\_EDGE\_PIPELINED | Samples the receiver pin on both RX clock edges: Q1 at the bit edge, Q2 mid-bit |
| `inst_enc` | `enc_8b10b` | 8b/10b encoder; KI selects K-characters |
| `inst_dec` | `dec_8b10b` | 8b/10b decoder; outputs byte, K flag, code error, disparity error |
| `inst_ser` | `ser` | 10-bit parallel-to-serial shifter on the TX clock |
| `inst_des` | `deserializer` | Serial-to-10-bit shifter on the RX clock, framed by `valid_in`, soft-resettable |
| `inst_gui` | `gui_mailbox` | PC UART, buffers, delivery handshake, RSA (see the mailbox reference) |

**Processes**

| Process | Clock | What it does |
| --- | --- | --- |
| `proc_dbg_tx`, `proc_dbg_rx` | TX / RX | Latch LD1 / LD2 the first time each side leaves idle; cleared by reset |
| \[trigger sync\] | TX | Two-flop synchronizer on `sig_from_trig`; makes a 1-clock pulse on its falling edge |
| \[TX idle\] | TX | Starts a message on that pulse; returns to idle when every byte has been read |
| \[serializer FSM\] | TX | s0: picks a comma (idle) or the mailbox byte, sets K for 0xFD, enables the encoder. s1: advances `sig_from_addr` if a byte was sent. s8: loads the encoded word into `ser`. s9: back to s0. 10 states = 10 bits per character |
| `proc_rx_sample` | RX | Registers the IDDR outputs into `sig_rx_edge` and `sig_rx_data` |
| `proc_phase_detect` | RX | Bang-bang phase detector: when the bit changes, an edge sample equal to the old bit means the clock is early, otherwise late. Votes to ±4, then flips a request toggle |
| `proc_phase_step` | 100 MHz | Syncs the requests, adds 8 steps per request to `sig_ps_pending` (cap ±64), and issues one MMCM phase step at a time, waiting for PSDONE. Idle while reset or unlocked |
| \[old aligner\] | RX | Legacy oversampling counter; still runs, output unused |
| \[deserializer control\] | RX rising | 10-bit comma shift register, first-comma latch, idle detection at s1 (with ±1-bit-shifted commas), 8-clock framing counter after each comma, resync handling, `sig_to_trig` pulse at message end |
| \[deserializer FSM\] | RX falling | s0: takes the deserializer word into the decoder. s1: latches the byte, advances the address. s2: raises write enable. s3–s9: wait. Times the write-enable pulse; sets `sig_to_len` at message end |
| \[idle edge detect\] | RX | Rising-edge detector on `sig_idlestate_rx` → `sig_idlestate_rxrising` |
| `proc_stats` | RX | Counts the six statistics for 2 s, snapshots them into `sig_stats`, flips `sig_stats_tog`, sets `sig_lock_bad` |
| `proc_resync` | RX | 4 code or disparity errors in a row → 1-clock `sig_resync`, which drops framing and re-hunts for a comma |
| `proc_watchdog` | 12 MHz | 2 bad stats windows in a row, or 5 s with no window → 1 ms reset of everything via `sig_rst` |
| \[comma counter\] | RX falling | Legacy; never counts (see above) |
| \[empty process\] | RX falling | Placeholder with no body |

**Function**

- `f_we_target(period_ns)`: converts \~125 ns into a number of RX clocks (2–9) minus 2 counter overhead. Feeds `const_we_target`, which the current code no longer uses: write-enable length is now a fixed \~150 ns count.
