# FSOC Project: FPGA Free-Space Optical Link

A two-board, full-duplex free-space optical communication link built on Digilent Cmod A7 FPGAs. Each board sends data to the other as light: from the FPGA pin, through a laser driver, across the air to a photodiode receiver, and back into the FPGA. On top of the raw link there is a chat system with end-to-end (textbook) RSA encryption, handled in hardware inside the FPGA, so you can type on one PC and read it on the other PC.

Started 2026-10-10 (repo created 2026-11-14). The link works: it is calibrated at **7.5 Mbit/s** and passes **27 kB messages with 0 code errors, 5 runs out of 5**.

This was a personal project for a while before it was a class project. I used my graduate-level FPGA course as the excuse to finally build it. The biggest hurdle was the digital design, which is what had kept me from attempting the idea, and the FPGA skills from the course are what let me execute it. It is still a work in progress and can get better later.

My lab partner, Ian Jobson, and I worked on the RSA encryption together. I did the rest: the optical hardware, the core VHDL design, the integration, and all of the debugging and testing on the boards. The MATLAB GUI and some supporting code were AI generated, as laid out in the disclosure below.

> I am fully disclosing any and all use of AI on this project. The details, and the open-source code I built on, are in [AI_USE.md](AI_USE.md) and [THIRD_PARTY.md](THIRD_PARTY.md). This is a learning project: the RSA is textbook RSA with demo keys and is **not secure**.

**Start here:** the story of how it got built, including the 3 a.m. troubleshooting, is in [docs/engineering-log.md](docs/engineering-log.md), and the bench photos and oscilloscope traces are in [docs/gallery.md](docs/gallery.md).

## How it works

```
PC (MATLAB chat GUI) <-UART 76 923 baud-> gui_mailbox (buffers, RSA, delivery handshake)
                                              |
                                           pin.vhd  (top level)
   8b/10b encode -> serializer -> FPGA pin 47 -> laser driver (Q1) -> LASER
                                                                        ~ light ~
   8b/10b decode <- deserializer <- clock recovery <- pin 48 <- receiver (Q2, Q3) <- PHOTODIODE
```

**Boards.** Board 1 sends green and receives blue. Board 2 sends blue and receives green, so each board's own laser sits beside a receiver it does not feed. The circuits can be calibrated for any color, but these are the colors the final version landed on.

**Line code.** 8b/10b, with K28.5 commas sent when idle so the receiver always has edges to lock onto. 10 line bits per byte at 7.5 Mbit/s gives 750 kB/s of payload.

**Clock recovery.** The receiver has no clock from the other board. A phase detector samples each bit at its edge and its middle (IDDR on both clock edges), then steers an MMCM with fine phase shift (about 30 ps per step) until the sampling point is centered in the bit.

**Reliability.** Statistics (characters, commas, code errors, disparity errors, messages, phase steps) are reported every 2 s. A watchdog resets the link if it loses lock, judged by how many commas arrive per second and whether the decoder is reporting code or disparity errors. The messaging layer echoes every message back, compares it byte for byte, and only then sends an AUTH character (K29.7). It retries in three rounds of three attempts, with 5 s and 10 s waits between rounds, before reporting failure.

**Encryption.** In CT mode each 30-byte block is encrypted with the other board's public key (256-bit RSA, e = 65537), sent as 64 hex characters, and decrypted with the receiver's private key. The RSA core is a shift-and-add modular multiplier with a 64-bit adder, running at 150 MHz. A decryption takes about 10 ms per block. PT mode skips the encryption.

**Hardware.** Dead-bug construction was required above about 2 to 5 Mbit/s, with one laser transmitter and one photodiode receiver per board. The transmitter is a 2SC3357 transistor with a speed-up capacitor, so the light follows the data in a simple fashion. The receiver is a biased photodiode into a common-base current-to-voltage stage and a switching stage that produces the 0/3.3 V logic level for the FPGA, with a trimmer to balance the high and low bit widths. The receiver inverts (light pulls its output low) and the FPGA flips it back (`sig_invert_rx`, which is 0 for pin-to-pin loopback tests and 1 once the laser circuit is in the path). The component list is in [docs/hardware.md](docs/hardware.md).

**Higher bit rates.** I never tested above 7.5 Mbit/s. Hand tuning the trimmers proved to be troublesome and exhausting. I would like to test higher once the trimmers are digital and there are auto-calibration features, along with a built-in PRBS bit-error tester and an eye-width scan using the phase stepper.

## Building it

1. Open `pin_to_pin/Pin_to_pin/pin/pin.xpr` in Vivado for the Cmod A7.
2. In `rsa_keys.vhd`, set `const_site_green` to `true` for the green board and `false` for the blue board, then build and program each board.
3. Run `gui_chatencrypt2.m` once per board (set each copy's COM port) and type a message.

The RSA keys in the repo are demo keys.

## Repository map

| Path | Contents |
| --- | --- |
| `docs/engineering-log.md` | The troubleshooting story, phase by phase |
| `docs/hardware.md` | The LTspice netlist and component list, per-board settings, calibration notes |
| `docs/gallery.md` | Bench photos and 34 numbered screenshots (scope captures, LTspice, GUI, timing), with a contents list |
| `docs/pin-vhd-reference.md` | AI-generated reference: every signal, process and function in the top level (`pin.vhd`) |
| `docs/mailbox-rsa-reference.md` | AI-generated reference: mailbox, link handshake, RSA core, keys and MATLAB GUI |
| `docs/log/` | Day-by-day progress log |
| `AI_USE.md`, `THIRD_PARTY.md` | AI disclosure, and credit for open-source code |
| `encoder/`, `decoder/` | Standalone Vivado projects for simulating the 8b/10b encoder and decoder |
| `pin_to_pin/Pin_to_pin/pin/` | The main Vivado project: top level `pin.vhd`, `gui_mailbox.vhd`, serializer, deserializer, RSA core and keys (`sources_1/imports/Downloads/`), constraints and testbenches |
| `pin_to_pin/Pin_to_pin/pin/gui_chatencrypt2.m` | MATLAB chat GUI (one copy per board, set the COM port). `gui_pin.m` is the earlier unencrypted GUI |
| `shcematic.*` | LTspice schematic and simulation files. These are out of date, see [docs/hardware.md](docs/hardware.md) for the final values |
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
- [ ] 512-bit RSA: tried on the boards, returned `[bad block]`, and was dropped for the demo

## FPGA resources

Digilent Cmod A7-35T (XC7A35T), final build: 22% of LUTs, 19% of registers, 40 of 50 block RAM tiles (the message buffers), 3 MMCMs. Timing met with the RSA core at 150 MHz (worst setup slack +0.60 ns).

## Tools

VHDL (Vivado, Cmod A7), LTspice, MATLAB (chat GUI), Digilent Analog Discovery 3 (scope, function generator and supplies).
