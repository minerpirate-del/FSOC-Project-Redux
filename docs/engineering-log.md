# Engineering log: how the link got built

The project told as the sequence of problems that had to be solved, from a parts list to a passed class demo. It is written from my bench notes, my chat history while building, and this repo's commits. Where AI helped with a step, the text says so, and the full statement is in [AI_USE.md](../AI_USE.md). Photos and scope traces from the bench are in the [gallery](gallery.md).

## At a glance

| Phase | What happened | Where it ended |
| --- | --- | --- |
| 1 | Parts and plan | Discrete photodiode and transistor receiver, 9 V laser rail, Analog Discovery 3 as the scope |
| 2 | LTspice laser driver and receiver front end | Both modelled, with a safe bring-up order |
| 3 | First lasers and photodiode | First green laser damaged, second one healthy, 1.3 to 1.4 V of signal once housed |
| 4 | Single-transistor receiver | Inverting receiver works |
| 5 | First optical link | Works to about 2 MHz, limit traced to an RC on one node |
| 6 | Two-transistor receiver | Common-base stage plus switch, about 3.5 MHz corner, set by the scope probe |
| 7 | FPGA on the link | First text over the laser at 5 Mbit/s |
| 8 | 7.5 Mbit/s and the clock recovery rewrite | Steady 7.5 Mbit/s with an auto-aligning receive clock |
| 9 | Two boards | Blue laser brought up, one Cmod A7 lost |
| 10 | Calibrating both links | 47 pF speed-up capacitor fixed a 140 ns turn-off, full duplex passed |
| 11 | Dead-bug build | Both links balanced on the soldered boards |
| 12 | Protocol debugging | 27 kB messages passing 5 times out of 5 |
| 13 | RSA, PT/CT mode, retry backoff | Encrypted chat, retry rounds required by the professor |
| 14 | After the demo | Demo passed, lab report submitted |

## Phase 1: parts and plan

- I started with a parts list for a free-space link that could eventually reach 100 Mbit/s, and a plan to prove the idea at 15 Mbit/s on a breadboard first.
- I decided on a discrete receiver, a photodiode into 2SC3357 RF transistors, because the op-amps I looked at could not reach the target speeds.
- The plan was two Cmod A7 boards sending blue one way and green the other, so the link would be full duplex.
- For test equipment I used the Analog Discovery 3 from my circuits class at ASU. I realized it would be a much better way to track a lot of things at once: it is the scope, the function generator and the supplies in one box. At about 30 MHz of bandwidth it was enough for the early rates, and the FPGA can only see digital levels, so it was never going to be a substitute for a scope.
- For the line code I had known about 8b/10b for months. The decision was between 8b/10b and Manchester coding, and I went with 8b/10b, which also gives the link a clean idle pattern (the K28.5 comma) for the receiver to lock onto.

## Phase 2: LTspice laser driver and receiver front end

- I built the laser driver and photodiode front end in LTspice, step by step, from a blank sheet. The schematic was built by hand and was not AI-generated. I had not used LTspice in a while, so I asked Claude for help finding the locations of buttons and components, and to explain parts and check my netlist as I went.
- LTspice has no laser, so the laser is a diode plus a behavioural light source. Every breadboard and probe parasitic is its own named part (the `Cfake_*` capacitors in the [netlist](hardware.md)).
- I fixed my own netlist mistakes along the way, a backwards laser diode and a floating base among them.
- I was terrified of frying my board. A classmate had already fried two, and I only had so many. Before touching real hardware I worked out a bring-up order built to protect it: driver into a dummy load first, a gentle first laser, and the receiver connected to the scope only.

## Phase 3: first laser, first photodiode

- I wired the first green laser from the wrong datasheet. I gave Claude the datasheet for the 518FB_P, thinking it would be identical to the 520 nm part I had actually bought. It is not: the pinout is different, and wired that way I reverse biased the laser.
- It would not light. Clearly I did not give up on it, as the rest of this phase shows. I proved my supply was good with an LED stand-in, mapped the pins with low-voltage diode tests on the Analog Discovery, and found that current only passed with pin 3 grounded and pin 2 hot, which did not match the datasheet.
- I checked the invoice against the datasheet and found the part was a 520EB_Q, with its anode on pin 1. The first green laser was damaged. A second one, wired correctly, drew about 57 mA with a 5.1 V drop, which matches the datasheet.
- The photodiode was its own fight. Signals were tiny and inconsistent until I found that the breadboard's ground rail only ran half its length, which had been starving half of the circuit.
- With both the laser and the photodiode in housings, the photodiode signal rose to 1.3 to 1.4 V.

## Phase 4 and 5: single-transistor receiver and the first optical link

- With over a volt of signal at the photodiode, I decided to feed it straight into a transistor: anything above about 1 V turns the transistor on, and the collector swings to the FPGA's 3.3 V logic level. It inverts, so light means a low output.
- I built it and measured how much margin it had by putting a card, tissue and layers of tape in the beam. Raising the load resistor from 1 kΩ to 2.2 kΩ roughly doubled the margin.
- For the first optical link end to end, the test signal came from the function generator in the Analog Discovery 3, and I probed with its scope as well.
- It worked up to about 2 MHz and then stopped. The working theory was stored charge in the transistor, but my own two-channel captures did not fit that. Node X, the photodiode node, was a slow RC curve, about 2.2 kΩ times 65 pF, and that was the real limit. That measurement is what led to the two-transistor receiver. See [screenshot 02](gallery.md#shot-02), [screenshot 04](gallery.md#shot-04), [screenshot 05](gallery.md#shot-05), [screenshot 06](gallery.md#shot-06), [screenshot 07](gallery.md#shot-07).

## Phase 6: two-transistor receiver

- I redesigned the receiver as a common-base stage, which hides the photodiode's capacitance behind the 2SC3357's low emitter impedance, followed by a second transistor as a switch to make a clean logic level. I modelled and tuned it in SPICE, then built it.
- This is where scope probe capacitance became one of the biggest factors in the entire project. The simulation and the bench disagreed at 5 MHz, and when I took the scope probe off the circuit the result changed dramatically. The probe's roughly 50 to 80 pF was setting the corner near 3.5 MHz.
- From then on I treated the probe as a component of the circuit, because it was. It is why the netlist carries `Cfake_x`, `Cfake_mid`, `Cfake_out` and `Cfake_pin`, why every measurement had to be read with the probe's loading in mind, and why probing the Q3 base later made the RF transistors oscillate. See [screenshot 12](gallery.md#shot-12), [screenshot 23](gallery.md#shot-23).
- I decided to stop chasing small gains and move to dead-bug wiring, with separate grounds and short leads.

## Phase 7: the FPGA joins the link

- Before the optical link could carry data I had to write the digital side. I designed the initial digital design mostly on my own over the course of more than a week, and it was some of the hardest work in the project. The result is the top-level `pin.vhd` you can read in this repo's original commits: the clocking, the transmit and receive state machines around the 8b/10b encoder and decoder, the serializer and deserializer hookup, and the receive sampling and alignment logic. The serializer and deserializer started from open-source code ([THIRD_PARTY.md](../THIRD_PARTY.md)). I had Claude write the early chat mailbox.
- I wired the Cmod A7 into the link (transmit on pin 47, receive on pin 48) and watched the 8b/10b comma pattern leave the board.
- I spotted crosstalk from the transmit pin into the receive pin, since they sat next to each other on the header, and moved them apart.
- Then I started chasing absolute junk data on the receive pin, from one end of the link to the other, and troubleshot it extensively. Claude suggested ambient light as the cause, but I was confident it was not: the photodiode sits in a housing behind a lens aimed at the laser, so it only collects light from that narrow direction, and I had calibrated its sensitivity against the receiver threshold, so room light could not be moving the signal that far. Shading the photodiode made no difference.
- To find the real cause I built an 8-row experiment table, modeled on a truth table, covering laser on or off, path blocked, probe position and supply. It showed that the 330 Ω resistor into pin 48 had never been connected at all, so the pin was floating.
- After that, the first text went over the laser at 5 Mbit/s, "sally eats by the sea shore", followed by bursts of a single-bit framing slip.

## Phase 8: 7.5 Mbit/s and the clock recovery rewrite

- I pushed to 7.5 Mbit/s and the link was electrically fine, but the receiver decoded junk. I compared the FPGA path in loopback, which was bit-exact, against the optical path, and measured the optical pulse widths from scope screenshots. They sat within about a third of a bit of ideal, so the fault had to be in the receive-side bit decision, not the light.
- My original receive clock was derived from plain logic, counting edges seen in the IDDR samples to guess where the middle of a bit was. It was not an MMCM. I ran that logic against the measured optical edge positions in a simulation, with Claude's help, and it locked at only 8 of 40 phase offsets, against 40 of 40 for ideal edges. Real optical edges were too ragged for it.
- I rewrote the receive clock as an auto-aligning clock recovery, which was a huge step for the whole project. The idea started as a phase slider in the GUI so I could hand-tune the sampling point. It became a loop that tunes it by itself: an MMCME2_ADV with dynamic fine phase shift (about 30 ps per step), steered by early and late votes from a double-edge IDDR sampler. If the sample at the edge disagrees with the sample in the middle, it votes to move the clock one way, and after enough votes in a row it takes a step. The sampling point now parks itself in the center of the bit. I had not heard of the MMCME2_ADV's dynamic phase shift before. Claude suggested it, and we researched it and implemented it together. It passed loopback on the first try. See [screenshot 15](gallery.md#shot-15), [screenshot 19](gallery.md#shot-19).
- Then I found the photodiode bias supply had been sitting at 2 V instead of 5 V. After fixing that, the result was a steady 7.5 Mbit/s optical link. See [screenshot 18](gallery.md#shot-18), [screenshot 20](gallery.md#shot-20).

## Phase 9: toward two boards

- I moved the photodiode bias onto the 9 V rail through a 220 Ω resistor and a 100 nF capacitor.
- I designed a delivery protocol for the link: echo the message back, compare it, then confirm with an AUTH byte. The mailbox code that implements it is AI-written.
- I brought up the blue laser and lost the first one by connecting it before its series resistor was in. I am not certain that is what killed it, since I could also have reverse biased it, but the missing resistor is the most likely cause. I brought up the second one with a slow ramp of the supply. Before wiring it I wrote hot and cold on the datasheet drawing ([screenshot 22](gallery.md#shot-22)).
- I found the blue laser's lasing cliff between 270 and 330 Ω. I also found that the green laser's all-or-nothing aiming came from its tight beam, so I used the lens in the photodiode housing as the light-level knob.
- Then I fried one of my Cmod A7 boards. I was messing around with the receiver and things were going great, when I noticed the board was really hot and not working properly. I turned off the laser and put my safety glasses on, and saw the board was showing a red light. I unplugged it and plugged it back in, and it was completely dead: it got hot within 10 seconds of power. I most likely touched the 9 V rail to the wrong place by accident.
- I borrowed my buddy's board and from then on powered the receiver's 3.3 V rail from the Analog Discovery instead of the Cmod.
- I also isolated why probing the Q3 base made the receiver's output stick near 1.7 V (the transistors oscillate when a probe loads that node), and caught back-powering through an unpowered FPGA pin.

## Phase 10: calibrating both links

- I measured the laser driver's turn-off with the scope: about 144 ns, which is longer than one bit. Base overdrive was my first suspect and it was not that. The real cause was stored charge in Q1, and a **47 pF speed-up capacitor** across the base resistor brought the turn-off down to 20 to 40 ns. See [screenshot 27](gallery.md#shot-27), [screenshot 28](gallery.md#shot-28), [screenshot 29](gallery.md#shot-29).
- At one point during calibration the K28.5 comma was fully visible on the scope for the first time, with very sharp peaks, which was a huge win. The photos are in the [gallery](gallery.md). See [screenshot 13](gallery.md#shot-13).
- I tuned the receiver threshold trimmer (R4) until the high and low pulse widths matched, using a WaveForms script that measures them. The script came from a separate Gemini chat. Its purpose was to report the widths in ns of everything above about 2 V and everything below about 0.7 V, so I could balance the two.
- The blue link balanced at 86.3 / 87.5 ns. The green link, after changing the laser resistor from 68 Ω to 51 Ω and decoupling both rails, balanced at 102 / 100 ns. See [screenshot 30](gallery.md#shot-30), [screenshot 33](gallery.md#shot-33).
- Full duplex then passed the software test in both directions.

## Phase 11: dead-bug build

- I soldered both complete boards dead-bug style: transistors, trimmers, decoupling, both receivers and both transmitters, every joint by hand.
- I brought each one up in stages: power only, then bias, then the photodiode, then the laser, and the FPGA last. I found and cleared a short on the 3.3 V rail.
- Both links balanced on the finished boards, at 103 / 107 ns and 104 / 97 ns. See [screenshot 34](gallery.md#shot-34), [screenshot 35](gallery.md#shot-35).
- Adding encryption later changed how the GUI handled the delivery status byte, and the fix was in the GUI, not the link.

## Phase 12: protocol debugging

- I added link statistics (code errors, disparity errors, commas per window) with a color-coded readout in the GUI.
- I designed the stress test that exposed the real bugs: 49 kB of repeated "x" passed, but a 27 kB English essay failed.
- The errors tracked message boundaries, which pointed at the deserializer being reset at the end of every message. Re-aligning only on a real resync fixed that.
- For the rest, I engineered troubleshooting steps into the GUI and mailbox to track exactly which bits were being lost on each try. I specified what they had to report, and the AI wrote the code. See [screenshot 38](gallery.md#shot-38).
- The reports showed single-bit flips with zero code errors, which pointed at a clock-domain crossing between the receive clock and the 12 MHz mailbox clock. The fix was a proper hand-off, plus a link-loss watchdog.
- The result was 27 kB messages with 0 code errors, 5 times out of 5.

## Phase 13: RSA, PT/CT mode, retry backoff

- Ian Jobson and I worked together on adding RSA encryption to the design that already worked, using AI help and open-source GitHub code (credited in [THIRD_PARTY.md](../THIRD_PARTY.md)).
- I integrated it into the link with a per-board key switch and a 150 MHz RSA clock. Timing failed at the 200 MHz RSA clock by 0.4 ns, so I moved to 150 MHz. See [screenshot 39](gallery.md#shot-39).
- For the demo I needed a way to switch each board between plaintext and encrypted mode: both plaintext is fast, both encrypted is slower, and mismatched garbles the message. I specified that, and it was built into the mailbox and GUI.
- The professor also required three rounds of retries with backoff. I implemented that in the mailbox myself, piece by piece, then raised the GUI's timeout from 20 s to 45 s so it outlasts the retries. See [screenshot 40](gallery.md#shot-40).
- I also tried 512-bit RSA. It printed "[bad block]" on the boards, and I dropped it when time ran short.
- The two reference documents in `docs/` were generated by AI from the code and are not my own descriptions of each signal.

## Phase 14: after the demo

- The class demo passed.
- I wrote and submitted the lab report myself.
