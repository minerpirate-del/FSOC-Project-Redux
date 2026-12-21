# AI Use Disclosure

I am fully disclosing all use of AI on this project. I used Claude (Anthropic) in a long running chat that covered the whole build, and a separate Gemini chat for one small script. The hardware, the measurements and the debugging were mine. This page lists, as plainly as I can, where AI wrote or helped with something.

## Where AI wrote or generated the work

- **The MATLAB chat GUI (`gui_chatencrypt2.m`)** is AI generated. It is based on the MATLAB GUIs my professor showed in class. The VHDL side of the GUI link (the first version of `gui_mailbox.vhd`) was written the same way, from the same templates.
- **The git repository and its organization.** Claude set up the repo, the logging script and this clean-up. I had not used GitHub this way before and wanted it done properly.
- **The reference documents** (`docs/pin-vhd-reference.md` and `docs/mailbox-rsa-reference.md`) are AI generated from my code. They are not my own descriptions of each signal or port, and the VHDL wins wherever they disagree.
- **First drafts of the README, engineering log and gallery captions** were written by Claude from my notes, my chat history and my corrections, then reworked by me.
- **A WaveForms pulse-width script** came from a separate Gemini chat. Its purpose was to report, in nanoseconds, the widths of everything above about 2 V and everything below about 0.7 V, which is what I used to balance the receiver.
- **The link-loss watchdog** was implemented by AI. **The diagnostic reports** (the per-try statistics that track which bits are lost) were my design, and the AI generated and implemented them, since much of that work lived in the MATLAB GUI. I tested each change on the boards.
- **RSA.** My lab partner, Ian Jobson, and I worked on the RSA together, using AI help and open-source GitHub code ([THIRD_PARTY.md](THIRD_PARTY.md)) to add encryption to the design that already worked. Most of the RSA code is AI-assisted or open source.

## Where AI was a helper

- **LTspice.** I had not used LTspice in a while, so I asked for help finding buttons and components in the program. The schematic was built by hand and is not AI generated.
- **Checking ideas.** I used Claude as a sounding board on circuit theory and design questions. The decisions were mine, including 8b/10b over Manchester coding, which I had known about for months, and the Analog Discovery 3 as the measurement setup. Suggestions that did not hold up were tested on the bench. One example is the MMCME2_ADV dynamic phase shift in the clock recovery: I had not heard of it, the AI suggested it, and we researched it and implemented it together.

## What I did myself

- **All of the hardware.** Component selection, soldering both dead-bug boards, tuning the trimmers, aiming the lasers, and every scope measurement.
- **The core digital design.** I designed the initial digital design mostly on my own, over the course of more than a week. It is the top-level `pin.vhd` in the repo's original commits. The serializer and deserializer started from open-source code, and the 8b/10b encoder and decoder are open source as well.
- **The auto-aligning clock recovery rewrite**, replacing my logic-derived receive clock with an MMCM that steps its own phase.
- **The 3-round retry backoff** the professor required, built piece by piece in the mailbox.
- **Overarching troubleshooting**, such as finding the slow node in the receiver, the unconnected resistor, the laser driver's turn-off delay, and the stress test that exposed the protocol bugs. Deciding what to test next and testing every change on real hardware.

The full account is in [docs/engineering-log.md](docs/engineering-log.md).
