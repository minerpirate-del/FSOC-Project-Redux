# Hardware: netlists and component list

This is the LTspice netlist for each board, lightly cleaned up from my own notes, with the real values the boards ended up with. **The netlist is the source of truth.** The LTspice schematic files in the repo (`shcematic.asc` and friends) are out of date and do not show the final values, so use the lists below.

Board 1 sends green and receives blue. Board 2 sends blue and receives green. The two boards use the same circuit with different component values, because the lasers and the light levels differ. Both run at 7.5 Mbit/s.

## Parts

| Ref | Part |
| --- | --- |
| Q1, Q2, Q3 | 2SC3357 (NPN RF transistor) |
| D1, blue board | ams OSRAM PLT5 450GB laser diode |
| D1, green board | ams OSRAM PLT5 520EB_Q laser diode (520 nm) |
| Photodiode | Hamamatsu S597x series, TO-18 package |
| Trimmers | Blue 3-lead trimmer potentiometers (one in the laser's current path, one in R4) |
| Supplies | 9 V for the laser and photodiode bias, 3.3 V (V+) for the receiver, both tied to the FPGA's ground |
| FPGA pins | TX on pin 47, RX on pin 48, through 330 Ω (`rpin`) |

## What is in the netlist and what is not

`Vfpga`, `V2`, `V3` and `vpd` are sources. `B1` and `B2` model the laser's light output and the photodiode's current, and `Tloss` is the optical loss between them. The `Cfake_*` capacitors are the stray capacitance of the probes, breadboard and wiring, put in as named parts so the simulation matches the bench (see Phase 6 of the [engineering log](engineering-log.md) for why the scope probe mattered so much). `Cfake_pd`, `Cfake_x`, `Cfake_mid`, `Cfake_out` and `cfake_pin` are not real components.

On the real boards the photodiode bias is 9 V through 220 Ω with 100 nF to ground. The 5 V source `vpd` in the netlist is the simulation's stand-in.

## Board 2: blue TX, green RX

Laser trimmer near full (not full). Receiver trimmer at max, supplemented with a 47 Ω resistor. The base resistor was raised from 470 Ω to 1 kΩ with a 47 pF capacitor in parallel.

```
Vfpga N003 0 PULSE(0 3.3 0 2n 2n {Tb} {2*Tb})
V2 vcc 0 9V
D1 P001 N004 LD
Q1 N004 N005 0 0 QF
Rb N005 N003 1k              ; with 47 pF in parallel
B1 popt 0 V=0.6*max(0,I(D1)-38m)
B2 pdbias pdout I=0.27*V(popt)*{Tloss}
Cfake_pd pdout pdbias 4p
re2 0 pdout 330
Q3 out N002 0 0 QF
Rc3 N001 out 470
V3 N001 0 3.3v
Cfake_x pdout 0 65p
rvb N001 vb 5.1k
R2 0 vb 2.2k
C3 0 vb 100n
Q2 c2 vb pdout 0 QF
rc2 N001 c2 1k
R3 N002 c2 2k
R4 0 N002 1k + trimmer       ; trimmer at max, plus 47 ohm
Cfake_mid 0 c2 50p
Cfake_out 0 out 10p
rlim vcc P001 150 + trimmer  ; trimmer near full
vpd pdbias 0 5v
rpin out fpga 330
cfake_pin 0 fpga 5p
.model LD D(Is=2e-28 N=3 Rs=5 Cjo=20p)
.model QF NPN(Is=1e-15 Bf=100 Tf=25p Cjc=0.65p Cje=1p Vaf=50)
.param Tloss=0.4
.param Tb=1/15Meg
.tran 0 {40*Tb}
```

## Board 1: green TX, blue RX

The laser resistor was changed from 68 Ω to 51 Ω. The receiver trimmer sits at about 25% active on a 1.1 kΩ resistor.

```
Vfpga N003 0 PULSE(0 3.3 0 2n 2n {Tb} {2*Tb})
V2 vcc 0 9V
D1 P001 N004 LD
Q1 N004 N005 0 0 QF
Rb N005 N003 470             ; with 47 pF in parallel
B1 popt 0 V=0.6*max(0,I(D1)-38m)
B2 pdbias pdout I=0.27*V(popt)*{Tloss}
Cfake_pd pdout pdbias 4p
re2 0 pdout 330
Q3 out N002 0 0 QF
Rc3 N001 out 470
V3 N001 0 3.3v
Cfake_x pdout 0 65p
rvb N001 vb 5.1k
R2 0 vb 2.2k
C3 0 vb 100n
Q2 c2 vb pdout 0 QF
rc2 N001 c2 1k
R3 N002 c2 2k
R4 0 N002 1.1k + trimmer     ; trimmer about 25% active
Cfake_mid 0 c2 50p
Cfake_out 0 out 10p
rlim vcc P001 51 + trimmer   ; trimmer at 0%
vpd pdbias 0 5v
rpin out fpga 330
cfake_pin 0 fpga 5p
.model LD D(Is=2e-28 N=3 Rs=5 Cjo=20p)
.model QF NPN(Is=1e-15 Bf=100 Tf=25p Cjc=0.65p Cje=1p Vaf=50)
.param Tloss=0.4
.param Tb=1/15Meg
.tran 0 {40*Tb}
```

## On both boards

- 1 µF and 100 nF capacitors in parallel from V+ to ground, and from 9 V to ground, at the circuit.
- Photodiode: cathode through 220 Ω to 9 V, 100 nF from the bias node to ground, anode to node X (`pdout`).
- All grounds, including the FPGA's, are tied together. Check every wire before power-up, because 9 V on any FPGA or 3.3 V node destroys the board.

## Calibration notes

| Topic | What I found |
| --- | --- |
| Base drive | A 470 Ω base alone left Q1 saturated for about 140 ns, longer than a bit. The 47 pF speed-up capacitor cut the turn-off to 20 to 40 ns |
| Green laser current | 68 Ω gave slow edges at OUT. 51 Ω with the trimmer at 0 fixed it |
| Blue laser current | 150 Ω plus the trimmer, near full. The blue laser's lasing cliff sits between 270 and 330 Ω |
| Receiver threshold | Set with the R4 trimmer until the high and low pulses at OUT are equal. Final results: blue link 86.3 / 87.5 ns, green link 102 / 100 ns on the breadboard, then 103 / 107 ns and 104 / 97 ns on the dead-bug boards |
| Lens | Too tight a spot saturates the photodiode. A looser lens gave cleaner bits |
| Probing | Never probe node Y (`N002`, the Q3 base): the probe's capacitance makes the RF transistors oscillate. Probe OUT or c2 |
| Power | The receiver's 3.3 V comes from the Analog Discovery 3, not the Cmod's Pmod 3.3 V pin |

At 15 Mbit/s each bit is 67 ns, so the 30 to 40 ns edges seen at 7.5 Mbit/s would take up half a bit. Both trimmers would need re-tuning before going faster.
