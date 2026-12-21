# Optical Link – Hardware Component Reference

*Reference written 2026-12-04, from the 256-bit RSA build.*

## Overview

Each board has one laser transmitter and one photodiode receiver, built dead-bug from 2SC3357 RF transistors. Board 1 sends green and receives blue; board 2 sends blue and receives green. Both run at 7.5 Mbit/s.

- **Transmitter:** the FPGA pin drives Q1, a low-side switch that turns the laser current on and off for each bit.
- **Receiver:** the photodiode's current goes into Q2, a common-base stage that turns small current changes into a voltage at node c2. A divider feeds that to Q3, which squares it up into a 0/3.3 V logic signal (OUT) for the FPGA.
- **Polarity:** light makes OUT go low, so pin.vhd inverts the received bit (`sig_invert_rx` = '1').

The LTspice netlist also contains B1, B2 and the `Cfake_*` parts. These model the laser's light output, the photodiode current and stray capacitance for simulation; they are not real components.

```
FPGA pin 47 -> Rb -> Q1 -> laser ~~~ light ~~~> photodiode -> Q2 -> Q3 -> 330 ohm -> FPGA pin 48
 (TX bit)             (switch)                  (other board)  (I-to-V)  (logic)     (RX bit)
```

The only path between the boards is the light; everything else is copper on one board. See the signal chain in the top-level README.

## Laser transmitter

Q1 switches the laser's ground side: FPGA bit high → Q1 on → laser lit. The two lasers need different current and base drive, so their resistor values differ.

| Part (netlist name) | Blue TX | Green TX | Job |
| --- | --- | --- | --- |
| 9 V supply (`V2`, `vcc`) | 9 V | 9 V | Laser supply |
| Rlim + trimmer (`rlim`) | 150 Ω + 100 Ω trimmer, near full | 51 Ω + trimmer at 0 | Sets laser current; the trimmer fine-tunes brightness |
| Laser diode (`D1`) | Blue laser (ams OSRAM PLT5 450GB) | Green laser (ams OSRAM PLT5 520EB\_Q, 520 nm) | Anode to Rlim, cathode to Q1 collector |
| Q1 | 2SC3357 | 2SC3357 | Low-side switch, emitter to ground |
| Base resistor (`Rb`) | 1 kΩ | 470 Ω | Limits base current drawn from the FPGA pin |
| Speed-up capacitor | 47 pF across Rb | 47 pF in series with 100 Ω, across Rb | Pulls charge out of the base at turn-off |
| FPGA TX pin (`Vfpga`) | `port_data_out_ser` | `port_data_out_ser` | 3.3 V logic bit stream |

**Why the speed-up capacitor:** without it, Q1 stayed saturated for about 140 ns after the bit ended, which is longer than one 133 ns bit. The capacitor dumps the stored base charge at each edge, so the light now follows the data. On the green board, the 100 Ω in series limits the capacitor's current spike into the base and damps ringing.

**Why 51 Ω on green:** with 68 Ω the green laser current was too low and the received edges ramped slowly. 51 Ω with the trimmer at 0 gave clean edges.

## Photodiode receiver

The receiver has three stages: a biased photodiode, a common-base current-to-voltage stage (Q2), and a switching stage (Q3) that makes a clean logic level. Node names match the netlist; X is the Q2 emitter and Y is the Q3 base.

**Stage 1: photodiode**

| Part | Value | Job |
| --- | --- | --- |
| Photodiode | — | Pin 1 (cathode) to the bias node, pin 3 (anode) to X. Light makes current flow from 9 V into X |
| Bias resistor | 220 Ω to 9 V | Feeds the reverse bias; with the capacitor, filters supply noise |
| Bias capacitor | 100 nF to ground | Holds the bias node steady (220 Ω × 100 nF ≈ 7 kHz corner) |

About 9 V of reverse bias lowers the photodiode's capacitance, which makes it faster.

**Stage 2: Q2, common-base current-to-voltage** (`Q2`, collector `c2`, base `vb`, emitter X = `pdout`)

| Part | Value | Job |
| --- | --- | --- |
| `rvb` / `R2` | 5.1 kΩ / 2.2 kΩ from 3.3 V | Holds Q2's base at about 1.0 V |
| `C3` | 100 nF | Makes the base an AC ground, so Q2 works as common-base |
| `re2` | 330 Ω, X to ground | Sets Q2's idle current (about 0.8 mA) and carries the photocurrent to ground |
| Q2 | 2SC3357 | Its emitter is a very low impedance, so the photodiode's capacitance barely slows it down |
| `rc2` | 1 kΩ to 3.3 V | Collector load: turns the change in Q2's current into a voltage at c2 |

Light adds current at X, which lowers Q2's emitter current. Q2's collector current drops, and c2 rises.

**Stage 3: Q3, switch to logic level** (`Q3`, base Y = `N002`, collector = OUT)

| Part | Value | Job |
| --- | --- | --- |
| `R3` | 2 kΩ, c2 to Y | Top of the threshold divider |
| `R4` | 1 kΩ + 47 Ω + trimmer (blue RX) or 1 kΩ + 100 Ω + trimmer (green RX), Y to ground | Bottom of the divider; the trimmer sets where Q3 switches, which balances the high and low bit widths |
| Q3 | 2SC3357 | Turns on when Y passes \~0.7 V and pulls OUT low |
| `Rc3` | 470 Ω to 3.3 V | Pull-up: OUT sits at 3.3 V when Q3 is off |
| `rpin` | 330 Ω, OUT to the FPGA pin | Limits current into the FPGA pin and damps ringing on the wire |

Light → c2 high → Y high → Q3 on → OUT low. That inversion is undone in pin.vhd.

## Power, decoupling and FPGA connections

Two rails feed each board: 9 V for the laser and photodiode bias, and 3.3 V (V+) for the receiver transistors. All grounds, including the FPGA's, are tied together.

| Item | Connection | Job |
| --- | --- | --- |
| 9 V supply | Rlim (laser), 220 Ω (photodiode bias) | Laser current and photodiode reverse bias; this wire can be long |
| V+ 3.3 V | From the Analog Discovery 3 supply | Feeds `rvb`, `rc2`, `Rc3`. Not taken from the Cmod's PMOD 3.3 V pin, which failed earlier |
| 100 nF + 1 µF | V+ to ground, at the circuit | Local decoupling: the 100 nF handles fast edges, the 1 µF slower dips |
| 100 nF + 1 µF | 9 V to ground, at the circuit | Same for the 9 V rail, which switches the laser current every bit |
| `port_data_out_ser` | FPGA pin → base network of Q1 | Transmit bit stream |
| `port_data_in_des` | OUT → 330 Ω → FPGA pin | Received bit stream |
| USB | Cmod A7 ↔ PC | Power for the FPGA and the 76 923 baud chat UART |

Check every wire before power-up: 9 V on any FPGA or 3.3 V node destroys the board.

## Calibration notes

The link is calibrated for 7.5 Mbit/s and passes 27 kB messages with 0 code errors, 5 out of 5. These are the settings and lessons that got it there.

| Topic | What we found |
| --- | --- |
| Base drive | A 470 Ω base alone left Q1 saturated \~140 ns; the 47 pF speed-up capacitor fixed it |
| Green laser current | 68 Ω gave slow edges at OUT; 51 Ω with the trimmer at 0 fixed it |
| Blue laser current | 150 Ω + trimmer near full; a tight beam at full current overdrove the receiver |
| Receiver threshold | Set with the R4 trimmer until high and low bits on OUT have equal widths |
| Lens focus | Too tight a spot saturates the photodiode; a looser lens gave cleaner bits |
| Probing | Never probe Y: the probe's capacitance makes Q3 oscillate. Probe OUT or c2 |
| Comma skew | 0–20 ns run-length skew on the comma stream is normal and harmless |

At 15 Mbit/s each bit is 67 ns, so the \~30–40 ns edges seen at 7.5 Mbit/s would take half a bit. Expect to re-tune both trimmers before moving up.
