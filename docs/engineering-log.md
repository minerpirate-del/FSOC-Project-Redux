# Engineering log: how the link got built

The project, told as the sequence of problems that had to be solved. It is reconstructed from my full chat history with Claude (837 turns) and from this repo's commits. It includes the wrong turns, both mine and the AI's.

Every entry carries a tag for who did the work:

| Tag | Meaning |
| --- | --- |
| **[Me]** | My own idea, measurement, build or diagnosis. The AI did not lead. |
| **[Me + AI]** | We worked it out together: I brought the bench results and decisions, the AI helped with analysis, simulation or code. |
| **[Mostly AI]** | The AI proposed the approach or wrote most of the code, and I tested and integrated it. |
| **[AI]** | The AI did it (for example the reference documents). |

Tags are my best honest call. The full history is the source if anyone wants to check.

## At a glance

| Phase | What happened | Where it ended |
| --- | --- | --- |
| 1 | Parts and plan | Discrete photodiode and transistor receiver, 9 V laser rail, Analog Discovery 3 as the scope |
| 2 | LTspice laser driver and receiver front end | Both modelled, with a safe hardware bring-up order |
| 3 | First lasers and photodiode | Green laser damaged by a wrong datasheet, second one healthy, 1.3 to 1.4 V of signal once housed |
| 4 | Single-transistor receiver | Inverted receiver works |
| 5 | First optical link | Works to about 2 MHz, limit traced to an RC on one node |
| 6 | Two-transistor receiver | Common-base stage plus switch, about 3.5 MHz corner |
| 7 | FPGA on the link | First text over the laser at 5 Mbit/s |
| 8 | 7.5 Mbit/s and the clock recovery rewrite | Steady 7.5 Mbit/s with an auto-aligning receive clock |
| 9 | Two boards | Blue laser brought up, one Cmod A7 lost |
| 10 | Calibrating both links | 47 pF speed-up capacitor fixed a 140 ns turn-off, full duplex passed |
| 11 | Dead-bug build | Both links balanced on the soldered boards |
| 12 | Protocol debugging | 27 kB messages passing 5 times out of 5 |
| 13 | RSA, PT/CT mode, retry backoff | Encrypted chat, retry rounds required by the professor |
| 14 | After the demo | Demo passed, roadmap to 100 Mbit/s |

## Phase 1: parts and plan

- Picked a discrete receiver (photodiode into 2SC3357 RF transistors) because op-amps could not reach the target speeds. **[Me + AI]**
- Planned two Cmod A7 boards sending blue one way and green the other, for full duplex. **[Me]**
- Chose the Analog Discovery 3 as the scope (about 30 MHz, enough for the early rates) and 8b/10b as the line code. **[Me + AI]**

## Phase 2: LTspice laser driver and receiver front end

- Built the laser driver and photodiode front end step by step in LTspice. The AI walked me through it. A laser is modelled as a diode plus a behavioural light source. **[Me + AI]**
- Caught my own netlist mistakes: a backwards laser diode, "3 F" instead of "3 pF", a floating base. **[Me + AI]**
- Worked out a safe hardware order before touching a real board: driver into a dummy load, gentle first laser, receiver to the scope only. **[Mostly AI]**

## Phase 3: first laser, first photodiode

- The first green laser was damaged. The AI had used the wrong datasheet (518FB_P instead of the 520EB_Q). I **caught the mismatch by checking the invoice against the datasheet** and told it so, after the laser had already been wired backwards. A second green laser, wired correctly, drew about 57 mA with a 5.1 V drop, which matches the datasheet. **[Me]**
- LED substitution and low-voltage diode tests to work out which pin was which, on my own initiative. **[Me]**
- Found that half of the breadboard's ground rail was not connected through, which had been starving half the electronics. **[Me]**
- With both parts in housings the photodiode signal rose to 1.3 to 1.4 V. **[Me]**

## Phase 4 and 5: single-transistor receiver and the first optical link

- Proposed the idea of feeding the photodiode straight into a transistor, with an inverted output (light means low). **[Me]**
- First optical link end to end, with a function generator as the data source. **[Me + AI]**
- It worked to about 2 MHz and then stopped. The AI's theory was stored charge in the transistor. **My own two-channel captures showed node X (the photodiode node) was a slow RC curve, about 2.2 kΩ times 65 pF.** The AI had it wrong, and I said so. **[Me]**

## Phase 6: two-transistor receiver

- Redesigned the receiver as a common-base stage (the 2SC3357's low emitter impedance hides the photodiode capacitance), followed by a second transistor as a switch to make a clean logic level. Modelled and tuned in SPICE, then built. **[Me + AI]**
- The sim and the bench disagreed at 5 MHz. I found that removing the scope probe changed the result dramatically, which showed that the probe's roughly 50 to 80 pF was setting the corner near 3.5 MHz. That corrected the AI's simulation. **[Me]**
- Decided to stop chasing small gains and go to dead-bug wiring, with separate grounds and short leads. **[Me]**

## Phase 7: the FPGA joins the link

- Wired the Cmod A7 into the link (TX on pin 47, RX on pin 48) and watched the 8b/10b comma pattern leave the board. **[Me]**
- Spotted crosstalk between adjacent header pins from TX into RX, and moved them apart. **[Me]**
- Chased garbage on the receive pin. The AI blamed ambient light. **I disagreed and showed it on the scope: covering or uncovering the photodiode made no difference.** The AI retracted. **[Me]**
- Built an 8-row experiment table (laser on/off, path blocked, probe position, supply) to find the cause. It showed that the 330 Ω resistor into pin 48 had never been connected, so the pin was floating. ("I am the ghost in question.") **[Me]**
- **First text over the laser at 5 Mbit/s**, "sally eats by the sea shore", followed by bursts of a one-bit framing slip. **[Me + AI]**

## Phase 8: 7.5 Mbit/s and the clock recovery rewrite

- Pushed to 7.5 Mbit/s. The link was electrically fine, but the receive logic decoded junk.
- Compared the FPGA path in loopback (bit-exact) against the optical path, and measured the optical pulse widths from scope screenshots. They sat within about a third of a bit of ideal, so the fault had to be in the receive-side bit decision. **[Me + AI]**
- Rewrote the receiver as an auto-aligning clock recovery: the receive clock comes from an MMCM with dynamic fine phase shift, steered by early/late votes from a double-edge (IDDR) sampler. It passed loopback on the first try. **[Me + AI]**
- Found the photodiode bias supply had been at 2 V instead of 5 V. After fixing it, **a steady 7.5 Mbit/s optical link.** **[Me]**

## Phase 9: toward two boards

- Moved the photodiode bias to the 9 V rail through a 220 Ω resistor and 100 nF capacitor. **[Me + AI]**
- Wrote a delivery protocol for the link: echo the message back, compare, then confirm with an AUTH byte. **[Me + AI]**
- Brought up the blue laser. The first blue laser was lost by connecting it without its series resistor first. I said so straight away, then brought the second one up with a slow voltage ramp. **[Me]**
- Lost one Cmod A7 board: a probe tip most likely bridged a 9 V row to the 3.3 V side. I stopped powering it as soon as it got hot. I got a replacement board. **[Me]**
- Isolated why probing the Q3 base made OUT stick near 1.7 V: the RF transistors oscillate when the probe's capacitance loads that node. Also caught back-powering through an unpowered FPGA pin. **[Me + AI]**

## Phase 10: calibrating both links

- Measured the laser driver's turn-off delay with the scope: **about 144 ns, longer than one bit.** The AI first blamed base overdrive and was wrong. The cause was stored charge, and a **47 pF speed-up capacitor** brought the turn-off to 20 to 40 ns. **[Me + AI]**
- Tuned the receiver threshold trimmer (R4) until the high and low pulse widths were equal, using custom WaveForms measurement scripts. The pulse-width script was my own; the AI added hysteresis. **[Me + AI]**
- Blue link balanced at 86.3 / 87.5 ns. Green link, after changing the laser resistor from 68 Ω to 51 Ω and decoupling the rails, balanced at **102 / 100 ns.** **[Me]**
- **Full duplex passed** the software test in both directions. **[Me]**

## Phase 11: dead-bug build

- Soldered both complete boards dead-bug style: transistors, trimmers, decoupling, both receivers and both transmitters. **[Me]**
- Brought each one up in stages (power only, then bias, then photodiode, then laser, then the FPGA last). Found and cleared a short on the 3.3 V rail. **[Me]**
- Both links balanced on the finished boards (103 / 107 ns and 104 / 97 ns). **[Me]**
- My lab partner's encryption change broke the GUI's delivery status byte; the fix was in the GUI, not the link. **[Me + AI]**

## Phase 12: protocol debugging

- Added link statistics (code errors, disparity errors, commas per window) and a colour-coded readout in the GUI. **[Me + AI]**
- Designed the stress test that exposed the real bugs: 49 kB of repeated "x" passed, but a 27 kB English essay failed. **[Me]**
- Noticed the errors tracked message boundaries, which led to the deserializer being reset at the end of every message. Re-aligning only on a real resync fixed it. **[Me + AI]**
- Asked for failure reports instead of more guessing. They showed single-bit flips with zero code errors, which pointed at a clock-domain crossing between the receive clock and the 12 MHz mailbox clock. The fix was a proper hand-off, plus a link-loss watchdog. **[Me + AI]**
- Result: **27 kB messages, 0 code errors, 5 times out of 5.** **[Me]**
- The AI wrote whole processes during this phase. The design decisions and bench diagnosis were mine.

## Phase 13: RSA, PT/CT mode, retry backoff

- My lab partner Ian Jobson and I added encryption. The RSA core was developed in Ian's own chat and came to me as files. I diffed it line by line, simulated both boards together in GHDL, then integrated it with a per-board key switch and a 150 MHz RSA clock. Mostly AI-written. **[Mostly AI]**
- Timing failed at the 200 MHz RSA clock by 0.4 ns, so I moved to 150 MHz. **[Me + AI]**
- The demo needed a way to switch between plaintext and encrypted mode on each board (both plaintext: fast; both encrypted: slower; mismatched: garbled). I specified it, and a mode switch was built into the mailbox and GUI. **[Me + AI]**
- Implemented the professor's required 3 rounds of retries with backoff in the mailbox myself, piece by piece. **[Me + AI]**
- An attempt at 512-bit RSA passed simulation but printed "[bad block]" on the boards. I dropped it when time ran short. **[Me + AI]**
- The three reference documents in this repo were written by the AI from the code and the netlist. **[AI]**

## Phase 14: after the demo

- Class demo passed. Lab report written and submitted by me. **[Me]**
- Roadmap, with the AI's help: a built-in PRBS bit-error tester and eye scan using the phase stepper, then a faster front end. The photodiode can do about 1 GHz, so the limit is the transistor stages and the wiring, not the dead-bug construction. **[Me + AI]**

## Where the AI was wrong

Listed so it is clear how much of the debugging was real engineering:

- The wrong green-laser datasheet, which led to the damaged laser.
- A stored-charge theory for the slow receiver (it was an RC on one node).
- The ambient-light theory for the garbage on the receive pin.
- A base-overdrive theory for the laser driver's slow turn-off.
- A "receiver busy" theory for the long-message failures.
- Several misread scope captures, and a simulation that the probe measurement proved wrong.
