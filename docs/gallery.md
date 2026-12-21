# Photo gallery

Photos and screenshots from the build. Part 1 is photos taken at the bench, in date order, and most were taken in the middle of troubleshooting, not for presentation, so they are messy on purpose. Part 2 is screenshots (oscilloscope captures, LTspice, the chat GUI and Vivado), numbered in the order they happened. The matching write-up for each stage is in the [engineering log](engineering-log.md).

## Contents

**Part 1: bench photos**

- [Simulation, 25 November 2026](#simulation-25-november-2026)
- [First light, 28 November to 1 December](#first-light-28-november-to-1-december)
- [The receiver part](#the-receiver-part)
- [Bench set-up, 1 to 2 December](#bench-set-up-1-to-2-december)
- [Tuning with the oscilloscope, 2 December, 12:49 AM](#tuning-with-the-oscilloscope-2-december-1249-am)
- [The dead-bug build](#the-dead-bug-build)

**Part 2: screenshots**

- [Simulation and the first optical link (Phases 2 to 5)](#simulation-and-the-first-optical-link-phases-2-to-5) (screenshots 02, 03, 04, 05, 06, 07, 08)
- [Two-transistor receiver (Phase 6)](#two-transistor-receiver-phase-6) (screenshots 11, 12)
- [FPGA on the link (Phases 7 and 8)](#fpga-on-the-link-phases-7-and-8) (screenshots 13, 14, 15, 16, 17, 18, 19, 20)
- [Two boards, two lasers (Phase 9)](#two-boards-two-lasers-phase-9) (screenshots 22, 23)
- [Calibrating both links (Phase 10)](#calibrating-both-links-phase-10) (screenshots 26, 27, 28, 29, 30, 31, 32, 33)
- [Dead-bug build (Phase 11)](#dead-bug-build-phase-11) (screenshots 34, 35)
- [Protocol debugging (Phase 12)](#protocol-debugging-phase-12) (screenshots 36, 37, 38)
- [RSA and the demo build (Phase 13)](#rsa-and-the-demo-build-phase-13) (screenshots 39, 40)

# Part 1: bench photos

## Simulation, 25 November 2026

![Vivado waveform of the serializer test bench](gallery/2026-11-25_serializer-simulation.jpg)

The serializer test bench in the Vivado simulator at 1:38 AM, photographed off the laptop screen. Each 10-bit code word is shifted out one bit per clock, and the word counter in the top rows steps 0, 1, 2, 3 as each word finishes. This is the stage before any light was involved. See Phase 7 of the log.

## First light, 28 November to 1 December

| | |
|---|---|
| ![Blocking the green laser from the photodiode](gallery/2026-11-28_blocking-green-laser-from-photodiode.jpg) | ![Blue laser spot on a playing card](gallery/2026-12-01_blue-laser-spot.jpg) |
| **28 Nov, blocking the green laser from the photodiode.** My hand in the green beam, to confirm that the signal on the scope was coming from the laser and nothing else. | **1 Dec, 1:35 AM, blue laser.** The blue beam on the back of a playing card, used as a target to check the spot. |

Earlier bench shots, not dated:

| | | |
|---|---|---|
| ![First breadboard with a green laser](gallery/undated_first-breadboard-green-laser.jpg) | ![Diode module with hand-written label](gallery/undated_diode-module-labelled.jpg) | ![Laser module with its two leads](gallery/undated_laser-module-leads.jpg) |
| An early breadboard with a green laser module lit and a 14-pin logic IC next to it. | One of the diode modules, labelled by hand on the barrel. | A laser module with its two stripped leads (one red). |

## The receiver part

![Photodiode in a hand](gallery/undated_photodiode-in-hand.jpg)

The photodiode is a small metal-can part with gold leads, shown in a palm for scale.

![Photodiode package drawing on the laptop](gallery/2026-12-01_photodiode-datasheet.jpg)

The package outline page (page 4 of 5) of the photodiode datasheet, from a file named `s5971_etc_kpin1025e`, read at 9:42 PM on 1 December. The outline shows a 4.7 mm can on a 2.54 mm lead circle, with three leads marked 1, 2 and 3 and the case.

## Bench set-up, 1 to 2 December

| | |
|---|---|
| ![Both laser modules on foam next to the breadboard](gallery/2026-12-01_bench-lasers-on-foam.jpg) | ![Breadboard with the green laser running](gallery/2026-12-02_breadboard-green-laser-a.jpg) |
| Both laser modules on foam pads next to the breadboard, with the FPGA board at the lower right. | The green link running on the breadboard at 12:49 AM, with a screwdriver resting on the second laser module. |

## Tuning with the oscilloscope, 2 December, 12:49 AM

![Scope trace of the received signal](gallery/2026-12-02_scope-trace-closeup.jpg)

The received signal on a Digilent Discovery 3 in WaveForms, channel 2, 100 MHz sampling, 2.5 µs each side of centre. The cursor sits at 2.336 µs and 1.954 V. Ringing is visible on the edges and the flat tops are uneven. See Phases 4 to 6 of the log for how the receiver was tuned.

| | |
|---|---|
| ![Laptop showing the scope next to the bench](gallery/2026-12-02_scope-and-bench-a.jpg) | ![Another view of the laptop and bench](gallery/2026-12-02_scope-and-bench-b.jpg) |
| The whole set-up at about midnight. At this stage the K28.5 comma was fully visible on the scope, which was a huge win. | Another view a moment later, with the K28.5 comma on screen again. The peaks are very sharp. |

![Breadboard and green laser, close up](gallery/2026-12-02_breadboard-green-laser-b.jpg)

## The dead-bug build

The final circuits were soldered dead-bug style: components held in the air by their own leads and soldered directly to each other, with grounds tied to a plain copper-clad board. There is no printed circuit board, and every joint was made by hand. Two of these boards were built, one for each end of the link, and they differ only slightly; the photos show one of them.

![Dead-bug circuit being built next to the copper board](gallery/build-in-progress_dead-bug-on-cardboard.jpg)

**In progress.** A circuit in the middle of being built on a piece of cardboard before it was joined to the board. Resistors, a 104 ceramic capacitor and a transistor are soldered leg to leg.

Photographed 21 December 2026, **after the project was done**. The dead bug is not fully wired in these photos: it was taken out of its box just to take pictures for this repo.

![Dead-bug board, photo a](gallery/2026-12-21_dead-bug-a.jpg)

**a.** The copper-clad board with the circuit, two blue trimmer potentiometers, soldered ground tie-downs, and jumper leads running off the board. The small circuit on the left is a separate sub-circuit with its own tape label.

| | |
|---|---|
| ![Dead-bug photo b](gallery/2026-12-21_dead-bug-b.jpg) | ![Dead-bug photo c](gallery/2026-12-21_dead-bug-c.jpg) |
| **b.** The small off-board sub-circuit: two resistors, a capacitor and a transistor on a header strip. | **c.** The transistor cluster from the side. The transistors are the small black three-lead parts, with their leads twisted and soldered to the resistors and capacitors. |
| ![Dead-bug photo d](gallery/2026-12-21_dead-bug-d.jpg) | ![Dead-bug photo e](gallery/2026-12-21_dead-bug-e.jpg) |
| **d.** The same board from a lower angle. | **e.** A closer, shallow-focus view of the same cluster. |

# Part 2: screenshots

Screenshots from WaveForms (the Analog Discovery 3's scope software), LTspice, the MATLAB chat GUI and Vivado. Dates come from the timestamps on the screenshots. I cropped out the desktop taskbar and anything unrelated to the project. Not every screenshot I took is here, only the ones that show something.

## Simulation and the first optical link (Phases 2 to 5)

<a id="shot-02"></a>

![Screenshot 02](gallery/screens/02-first-optical-link-square-wave.jpg)

**02, 28 Nov.** The first light-to-receiver link: a clean, slow square wave carried through the air and read on the Analog Discovery 3. This is the first time the idea worked at all.

<a id="shot-03"></a>

![Screenshot 03](gallery/screens/03-receiver-clean-low-freq.jpg)

**03, 28 Nov.** The single-transistor receiver following the laser cleanly at a low frequency (10 µs per division).

<a id="shot-04"></a>

![Screenshot 04](gallery/screens/04-receiver-dead-time-5mhz.jpg)

**04, 28 Nov.** The same receiver at a higher frequency (200 ns per division). The pulses are rounded and no longer reach clean flat tops, which was the first sign of a speed limit.

<a id="shot-05"></a>

![Screenshot 05](gallery/screens/05-two-channel-nodeX-diagnosis.jpg)

**05, 28 Nov.** Two channels at once, which is how I found the real limit. The slow, rounded trace is the photodiode node (node X), and it behaves like a slow RC curve. See Phase 5 of the [log](engineering-log.md).

<a id="shot-06"></a>

![Screenshot 06](gallery/screens/06-two-channel-nodeX-diagnosis-2.jpg)

**06, 28 Nov.** A second view of the same measurement, with the slow node plotted against the signal that should switch the transistor.

<a id="shot-07"></a>

![Screenshot 07](gallery/screens/07-ltspice-rc-limit.jpg)

**07, 28 Nov.** LTspice reproducing the RC-limited response from the bench (green is the photodiode node, blue is the output). Getting the simulation to match the real oscilloscope is what made it trustworthy for the redesign.

<a id="shot-08"></a>

![Screenshot 08](gallery/screens/08-tx-current-7p5mhz.jpg)

**08, 28 Nov.** Laser current at the 7.5 test rate, to show the transmitter itself was keeping up and was not the bottleneck.

## Two-transistor receiver (Phase 6)

<a id="shot-11"></a>

![Screenshot 11](gallery/screens/11-two-transistor-hardware.jpg)

**11, 29 Nov.** The two-transistor receiver built on the breadboard, swinging close to the full 0 to 3.3 V logic range.

<a id="shot-12"></a>

![Screenshot 12](gallery/screens/12-sim-vs-bench-side-by-side.jpg)

**12, 29 Nov.** Simulation next to the bench capture after calibrating the model. The scope probe's capacitance is in the simulation as its own named part, which is why the two finally agree. See Phase 6 of the [log](engineering-log.md).

## FPGA on the link (Phases 7 and 8)

<a id="shot-13"></a>

![Screenshot 13](gallery/screens/13-fpga-tx-first-comma.jpg)

**13, 29 Nov.** The first comma: the FPGA's 8b/10b pattern coming out of the receiver after crossing the air.

<a id="shot-14"></a>

![Screenshot 14](gallery/screens/14-5mbps-out-clean.jpg)

**14, 29 Nov.** The receiver output at 5 Mbit/s after the circuit was cleaned up. This is the trace behind the first working text link.

<a id="shot-15"></a>

![Screenshot 15](gallery/screens/15-7p5mbps-capture-decoded.jpg)

**15, 29 Nov.** A capture at 7.5 Mbit/s showing how the signal degraded at the higher rate. I measured pulse widths off captures like this one to work out where the bit decisions were going wrong.

<a id="shot-16"></a>

![Screenshot 16](gallery/screens/16-gui-repeating-16-byte-junk.jpg)

**16, 29 Nov.** The chat GUI receiving 16 bytes of repeating junk. This is the bad test, the "before" shot.

<a id="shot-17"></a>

![Screenshot 17](gallery/screens/17-gui-loopback-que-paso.jpg)

**17, 29 Nov.** A loopback test with the inverting setting on (`sig_invert_rx`). With that setting on, the text was always going to come back as junk, so this is not a failure of the link. The message "que paso" comes back scrambled.

<a id="shot-18"></a>

![Screenshot 18](gallery/screens/18-7p5mbps-full-swing.jpg)

**18, 29 Nov.** Full-swing 7.5 Mbit/s after I fixed the photodiode bias supply, which had been sitting at 2 V instead of 5 V.

<a id="shot-19"></a>

![Screenshot 19](gallery/screens/19-cdr-phase-loop-locked.jpg)

**19, 29 Nov.** The clock recovery working. The FPGA pins carrying the early and late requests are probed, and you can watch the phase loop lock and dither.

<a id="shot-20"></a>

![Screenshot 20](gallery/screens/20-gui-7p5mbps-working.jpg)

**20, 29 Nov.** The chat GUI at 7.5 Mbit/s over the laser. The first character of the first message came through damaged, and then "wow!", "i have data!" and "outstanding work!" all arrived intact.

## Two boards, two lasers (Phase 9)

<a id="shot-22"></a>

![Screenshot 22](gallery/screens/22-blue-laser-datasheet-hot-cold.jpg)

**22, 30 Nov.** The blue laser's datasheet drawing with my own "hot" and "cold" written on the anode and cathode, so I would not wire it backwards. I had already lost a laser to a wiring mistake, and I was not going to lose another.

<a id="shot-23"></a>

![Screenshot 23](gallery/screens/23-probe-induced-oscillation.jpg)

**23, 30 Nov.** The oscillation that appeared whenever I probed the second transistor's base. Channel 1 sits near 1.6 V with a ripple, instead of switching cleanly. This is the probe-loading problem from Phase 9 of the [log](engineering-log.md).

## Calibrating both links (Phase 10)

<a id="shot-26"></a>

![Screenshot 26](gallery/screens/26-tx-collector-skew.jpg)

**26, 1 Dec.** The laser driver's collector at 500 kHz. The high and low times are skewed, which was the first hint that the transmit side had a problem.

<a id="shot-27"></a>

![Screenshot 27](gallery/screens/27-tx-turnoff-delay-1k.jpg)

**27, 1 Dec.** The turn-off measured at the collector: about 140 ns of delay, longer than a bit, and it did not change when the base resistor was changed to 1 kΩ.

<a id="shot-28"></a>

![Screenshot 28](gallery/screens/28-tx-speedup-before.jpg)

**28, 1 Dec.** The turn-off measurement with both channels, before the speed-up capacitor was added.

<a id="shot-29"></a>

![Screenshot 29](gallery/screens/29-tx-speedup-after-47pf.jpg)

**29, 1 Dec.** The same measurement after adding a 47 pF capacitor across the base resistor. The turn-off delay dropped to about 20 to 40 ns.

<a id="shot-30"></a>

![Screenshot 30](gallery/screens/30-blue-link-balanced.jpg)

**30, 1 Dec.** The blue link balanced at 7.5 Mbit/s: 86.3 ns above 2 V and 87.5 ns below 0.8 V.

<a id="shot-31"></a>

![Screenshot 31](gallery/screens/31-green-slow-edge.jpg)

**31, 2 Dec.** The green link before its current fix, with a slow light-on edge from running too close to the laser's threshold.

<a id="shot-32"></a>

![Screenshot 32](gallery/screens/32-green-9v-rail-ringing.jpg)

**32, 2 Dec.** The green transmitter's node measured to ground (not across the 51 Ω resistor). It shows the 9 V supply wire ringing, which is why both rails got decoupling capacitors.

<a id="shot-33"></a>

![Screenshot 33](gallery/screens/33-green-link-calibrated.jpg)

**33, 2 Dec.** The green link calibrated: 102.2 ns above 2 V and 99.8 ns below 0.8 V.

## Dead-bug build (Phase 11)

<a id="shot-34"></a>

![Screenshot 34](gallery/screens/34-deadbug-both-links-1.jpg)

**34, 3 Dec.** Both links on the scope at once on the dead-bug boards, before the final trimming. The widths are still uneven (109 and 117 ns on one link, 88 and 139 ns on the other).

<a id="shot-35"></a>

![Screenshot 35](gallery/screens/35-deadbug-both-links-balanced.jpg)

**35, 3 Dec.** Both dead-bug links balanced, with the measurement panel showing 102.9 ns above 2 V and 107.4 ns below 0.8 V on one link, and 104.0 ns and 97.3 ns on the other.

## Protocol debugging (Phase 12)

<a id="shot-36"></a>

![Screenshot 36](gallery/screens/36-gui-27k-essay-with-stats.jpg)

**36, 3 Dec.** Two chat GUIs with the 27 kB essay and the live link-statistics line along the bottom. This run ended [UNSUCCESSFUL], one of the failing runs that led to the protocol fixes.

<a id="shot-37"></a>

![Screenshot 37](gallery/screens/37-stats-stuck-receiver.jpg)

**37, 3 Dec.** The statistics line catching a stuck receiver: more than a million code errors on one side. This is what led to the resync fix.

<a id="shot-38"></a>

![Screenshot 38](gallery/screens/38-failure-reports.jpg)

**38, 4 Dec.** The failure reports from the troubleshooting steps I added to the GUI and mailbox, which show exactly what was lost on each try (for example, an echo that came back 5 bytes when 4 were sent). This is how the clock-domain crossing bug was found.

## RSA and the demo build (Phase 13)

<a id="shot-39"></a>

![Screenshot 39](gallery/screens/39-timing-report-rsa-clock.jpg)

**39, 4 Dec.** The Vivado timing report for the RSA clock, with negative slack of 0.404 ns and 12 failing endpoints. Dropping the RSA clock from 200 MHz to 150 MHz fixed it.

<a id="shot-40"></a>

![Screenshot 40](gallery/screens/40-gui-pt-ct-sent.jpg)

**40, 4 Dec.** The final GUIs with the PT and CT buttons and [SENT] messages. The statistics line shows 100% commas and zero code errors. This is the demo state.
