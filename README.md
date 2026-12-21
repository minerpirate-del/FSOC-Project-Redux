# FSOC Project: FPGA Free-Space Optical Link

A two-board, full-duplex free-space optical communication link built on Digilent Cmod A7 FPGAs. Each board sends data to the other as light, from the FPGA pin through a laser driver, across the air to a photodiode receiver, and back into the FPGA. On top of the raw link there is a chat system with end-to-end (textbook) RSA encryption, so you can type on one PC and read it on the other PC.

Started 2026-10-10 (repo created 2026-11-14). The link works: it is calibrated at **7.5 Mbit/s** and passes **27 kB messages with 0 code errors, 5 runs out of 5**.

Built for an FPGA class with my lab partner, Ian Jobson, who co-developed the RSA encryption. I built the optical hardware and did the integration, debugging and testing on the boards.

> This is a learning and demonstration project. The RSA is textbook RSA with 256-bit keys and is **not secure**. See [AI_USE.md](AI_USE.md) for how AI was used.

## How it works

```
PC (MATLAB chat GUI) <-UART 76 923 baud-> gui_mailbox (buffers, RSA, delivery handshake)
                                              |
                                           pin.vhd  (top level)
   8b/10b encode -> serializer -> FPGA pin 47 -> laser driver (Q1) -> LASER
                                                                        ~ light ~
   8b/10b decode <- deserializer <- clock recovery <- pin 48 <- receiver (Q2, Q3) <- PHOTODIODE
```

- **Boards.** Board 1 sends green and receives blue. Board 2 sends blue and receives green, so each board's own laser sits beside a receiver it does not feed.
- **Line code.** 8b/10b, with K28.5 commas sent when idle so the receiver always has edges to lock onto. 10 line bits per byte at 7.5 Mbit/s gives 750 kB/s of payload.
- **Clock recovery.** The receiver has no clock from the other board. A bang-bang phase detector samples each bit at its edge and its middle (IDDR on both clock edges), then steers an MMCM with fine phase shift (about 30 ps per step) until the sampling point is centred in the bit.
- **Reliability.** Statistics (characters, commas, code errors, disparity errors, messages, phase steps) are reported every 2 s. A watchdog resets the link if it loses lock. The messaging layer echoes every message back, compares it byte for byte, and only then sends an AUTH character (K29.7). It retries in three rounds of three attempts, with 5 s and 10 s waits between rounds, before reporting failure.
- **Encryption.** In CT mode each 30-byte block is encrypted with the other board's public key (256-bit RSA, e = 65537), sent as 64 hex characters, and decrypted with the receiver's private key. The RSA core is a shift-and-add modular multiplier with a 64-bit adder, running at 150 MHz. A decryption takes about 10 ms per block. PT mode skips the encryption.

## Building it

1. Open `pin_to_pin/Pin_to_pin/pin/pin.xpr` in Vivado for the Cmod A7.
2. In `rsa_keys.vhd`, set `const_site_green` to `true` for the green board and `false` for the blue board, then build and program each board.
3. Run `gui_chatencrypt2.m` once per board (set each copy's COM port) and type a message.

The RSA keys in the repo are demo keys.

## Hardware

Dead-bug construction, with one laser transmitter and one photodiode receiver per board. The transmitter is a 2SC3357 low-side switch with a speed-up capacitor, so the light follows the data. The receiver is a biased photodiode into a common-base current-to-voltage stage and a switching stage that produces the 0/3.3 V logic level for the FPGA, with a trimmer to balance the high and low bit widths.

Full component-by-component description, values and calibration notes are in [docs/hardware.md](docs/hardware.md).

## Repository map

| Path | Contents |
| --- | --- |
| `docs/engineering-log.md` | The troubleshooting story, phase by phase, with who did what on each step |
| `docs/hardware.md` | Circuit description, component values, calibration lessons |
| `docs/pin-vhd-reference.md` | Every signal, process and function in the top level (`pin.vhd`) |
| `docs/mailbox-rsa-reference.md` | Mailbox, link handshake, RSA core, keys and MATLAB GUI reference |
| `docs/gallery.md` | Photos from the bench: oscilloscope traces, the laser and photodiode, the dead-bug build |
| `docs/log/` | Day-by-day progress log |
| `encoder/`, `decoder/` | Standalone Vivado projects for simulating the 8b/10b encoder and decoder ([8b10b_VHDL](https://github.com/fransschreuder/8b10b_VHDL) by Frans Schreuder, Apache-2.0) |
| `pin_to_pin/Pin_to_pin/pin/` | The main Vivado project: top level `pin.vhd`, `gui_mailbox.vhd`, serializer, deserializer, RSA core and keys (`sources_1/imports/Downloads/`), constraints and testbenches |
| `pin_to_pin/Pin_to_pin/pin/gui_chatencrypt2.m` | MATLAB chat GUI (one copy per board, set the COM port). `gui_pin.m` is the earlier unencrypted GUI |
| `shcematic.*` | LTspice schematic and simulation files for the laser and receiver circuits (file name spelled as committed) |
| `wiring diagram and notes.txt` | Early wiring notes |

## Status

- [x] 8b/10b encoder and decoder simulated
- [x] Serializer and deserializer, with a pin-to-pin loopback on one board (first passed 2026-11-25, with a 100 MHz clock from the MMCM)
- [x] Laser transmitter and photodiode receiver designed in LTspice and built (green and blue)
- [x] Clock recovery by MMCM phase stepping
- [x] Two-board optical link at 7.5 Mbit/s, 27 kB messages with no code errors
- [x] Delivery handshake (echo, compare, AUTH, retry) and link-loss watchdog
- [x] Encrypted chat over the link (256-bit textbook RSA) with a MATLAB GUI
- [x] Plaintext/ciphertext mode switch and the professor's 3-round retry backoff
- [ ] 512-bit RSA: passes simulation, but returned `[bad block]` on the boards, so it was dropped for the demo (timing is the first suspect)
- [ ] Higher bit rates: a built-in PRBS bit-error tester and eye-width scan using the phase stepper
- [ ] Faster receiver front end (the 1.6 pF photodiode can do far more than the current transistor stages)

## FPGA resources

Digilent Cmod A7-35T (XC7A35T), final build: 22% of LUTs, 19% of registers, 40 of 50 block RAM tiles (the message buffers), 3 MMCMs. Timing met with the RSA core at 150 MHz (worst setup slack +0.60 ns).

## Tools

VHDL (Vivado, Cmod A7), LTspice, MATLAB (chat GUI), Digilent Analog Discovery 3 (scope and supplies).
