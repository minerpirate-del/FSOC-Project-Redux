# AI Use Disclosure

I set out to avoid AI on this project and to disclose it wherever I used it (see the log from 2026-11-14). This file collects that disclosure in one place. The step-by-step version, with a tag on every troubleshooting step, is in [docs/engineering-log.md](docs/engineering-log.md).

**What I did myself**
- All hardware: component selection, soldering both dead-bug boards, tuning the trimmers, aligning the lasers, and every scope measurement.
- The debugging that decided the outcome: finding the slow node in the receiver, refuting the ambient-light theory, finding the unconnected resistor, measuring the laser driver's turn-off delay, designing the stress test, and requesting failure reports until the clock-domain bug showed up.
- Decisions about direction, and testing every change on real hardware.

**Where Claude (Anthropic) helped**
- Setting up this git repo (log, 2026-11-14).
- Building the chat GUI and its VHDL mailbox, based on my professor's MATLAB GUI templates (log, 2026-11-23).
- Walking through LTspice models, circuit theory and 8b/10b, and reading my scope captures to suggest causes and fixes. Several suggestions were wrong, and I caught them with measurements (listed at the end of the engineering log).
- Writing and editing VHDL in `pin.vhd` and `gui_mailbox.vhd`, for example parts of the clock recovery, the link watchdog and the clock-domain hand-off. I specified, built, tested and debugged each of those on the boards. I wrote the 3-round retry backoff in the mailbox myself, with guidance.
- The reference documents in `docs/`, written from the code and netlist.

**Other people and code**
- RSA encryption: my lab partner, Ian Jobson, developed the RSA core and keys in his own work, using AI (most of the RSA code was AI-written). I integrated it into the link, added the per-board key switch, the 150 MHz RSA clock and the plaintext/ciphertext mode switch, and tested it.
- 8b/10b encoder and decoder: [8b10b_VHDL](https://github.com/fransschreuder/8b10b_VHDL) by Frans Schreuder (Apache-2.0), derived from Chuck Benz's Verilog.

I can explain how each part of the design works and how it was tested.
