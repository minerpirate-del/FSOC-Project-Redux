# Photo gallery

Photos taken at the bench while the project was being built, in date order. Most were taken in the middle of troubleshooting, not for presentation, so they are messy on purpose. The matching write-up for each stage is in the [engineering log](engineering-log.md).

## Simulation, 25 November 2026

![Vivado waveform of the serializer test bench](gallery/2026-11-25_serializer-simulation.jpg)

The serializer test bench in the Vivado simulator at 1:38 AM, photographed off the laptop screen. Each 10-bit code word is shifted out one bit per clock, and the word counter in the top rows steps 0, 1, 2, 3 as each word finishes. This is the stage before any light was involved. See Phase 7 of the log.

## First light, 28 November to 1 December

| | |
|---|---|
| ![Green laser module under test](gallery/2026-11-28_green-laser-test.jpg) | ![Blue laser spot on a playing card](gallery/2026-12-01_blue-laser-spot.jpg) |
| **28 Nov, green laser under test.** The green module on the bench, lit, with the scope software open on the laptop. | **1 Dec, 1:35 AM, blue laser.** The blue beam on the back of a playing card, used as a target to check the spot. |

Earlier bench shots, not dated:

| | | |
|---|---|---|
| ![First breadboard with a green laser](gallery/undated_first-breadboard-green-laser.jpg) | ![Laser module with hand-written label](gallery/undated_laser-module-labelled.jpg) | ![Laser module with its two leads](gallery/undated_laser-module-leads.jpg) |
| An early breadboard with a green laser module lit and a 14-pin logic IC next to it. | One of the laser modules, with a hand-written marking on the barrel. | A laser module with its two stripped leads (one red). |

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
| The whole set-up at about midnight: scope on the laptop, the breadboard, and the green beam on the table. | A moment later, with a different trace on screen as the settings were changed. |

![Breadboard and green laser, close up](gallery/2026-12-02_breadboard-green-laser-b.jpg)

## The dead-bug build

The final circuits were soldered dead-bug style: components held in the air by their own leads and soldered directly to each other, with grounds tied to a plain copper-clad board. There is no printed circuit board, and every joint was made by hand. Two of these boards were built, one for each end of the link, and they differ only slightly; the photos below show one of them.

![Dead-bug circuit being built next to the copper board](gallery/build-in-progress_dead-bug-on-cardboard.jpg)

**In progress.** A circuit in the middle of being built on a piece of cardboard before it was joined to the board. Resistors, a 104 ceramic capacitor and a transistor are soldered leg to leg.

Finished boards, photographed 21 December 2026:

![Dead-bug board, overview](gallery/2026-12-21_dead-bug-board-overview.jpg)

The copper-clad board with the circuit, two blue trimmer potentiometers, soldered ground tie-downs, and jumper leads running off the board. The small circuit on the left is a separate sub-circuit with its own tape label.

| | |
|---|---|
| ![Dead-bug board from another angle](gallery/2026-12-21_dead-bug-board-angle.jpg) | ![Transistor cluster side view](gallery/2026-12-21_dead-bug-side-circuit.jpg) |
| The same board from a lower angle. | The small off-board sub-circuit: two resistors, a capacitor and a transistor on a header strip. |

| | |
|---|---|
| ![Transistor cluster on the dead-bug board](gallery/2026-12-21_dead-bug-transistor-cluster.jpg) | ![Dead-bug closeup](gallery/2026-12-21_dead-bug-closeup.jpg) |
| The transistor cluster from the side. The transistors are the small black three-lead parts, with their leads twisted and soldered to the resistors and capacitors. | A closer, shallow-focus view of the same cluster. |
