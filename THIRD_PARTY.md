# Third-party code and credit

This project uses open-source code written by other people. It is credited here, with the licenses where the files carry them.

## 8b/10b encoder and decoder

- Files: `enc_8b10b.vhd` and `dec_8b10b.vhd` (in `encoder/` and `decoder/`, and imported into the main Vivado project).
- Source: [8b10b_VHDL](https://github.com/fransschreuder/8b10b_VHDL) by Frans Schreuder, which is derived from the 8b/10b Verilog implementation by Chuck Benz.
- License: Apache License 2.0 (Frans Schreuder, 2020), with Chuck Benz's copyright notice (2002) kept in the file headers.

## Serializer and deserializer

- Files: `ser.vhd` and `des.vhd`.
- These were adapted from open-source code and then modified for this link (10-bit words, the soft reset, the integration with the clock recovery).
- **Original source and license: to be added** (the file headers do not name it).

## RSA encryption

- Files: `rsa_core.vhd` and `rsa_keys.vhd`.
- Developed by my lab partner, Ian Jobson, and me, using AI and open-source RSA code from GitHub, and then integrated into this design by me.
- **Original open-source repositories and licenses: to be added.** The files carry a short "Educational RSA" header but no repository link.
- The keys in `rsa_keys.vhd` are demo keys. The RSA here is textbook RSA and is not secure.

## Course material

- The MATLAB chat GUI (`gui_chatencrypt2.m`) and the first mailbox are based on GUI templates from my professor's class.

## Tools

LTspice, Vivado and WaveForms are the tools used to build the project, and are not part of the repository.
