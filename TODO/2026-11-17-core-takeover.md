# Taking over the radio core, block by block

The gateware wraps the Hermes-Lite 2 radio core (`radio.v` and its
modules, unpacked from the archive in `gateware/source/` at build time).
Everything around it is already this project's: the Pi transport (I2S on
a Pi 4, RP1 PIO on a Pi 5), the framed SPI command protocol, the AD9866
start-up sequencer, the keying watchdog and PA gating, and, since the
rework of [gateware/docs/core-rework.md](../gateware/docs/core-rework.md),
the receive filter. This plan replaces the rest of the core one block at
a time, inside the core, until no Hermes-Lite 2 module is left and the
core is a set of this project's own components.

## Why

- **Size and margin.** Measured in the A+B Pi 5 image (seed 1), the
  receivers' CIC decimators alone are 45% of the device; the core's
  datapaths run at full width for every receiver.
- **Our own tools.** Blocks written for the device and for a young
  synthesis, placement and routing flow: registered, pipelined, no
  vendor-specific inference tricks, each with its own testbench.
- **Only what the product uses.** Features no client can reach (the
  FPGA-side VNA scanner, the board-to-board link, the envelope PWM, the
  debug paths) are not carried.
- **An interface designed for the daemon.** The core decodes Protocol 1's
  control registers and computes NCO phase words in the FPGA; the daemon
  could send what the gateware needs directly.
- **A varied, verified diet for our own toolchain.** Each stage gives it a
  new design shape with a reference, Quartus fits that pass and fail, and
  a bitstream proven on the board.

## Principles

1. **Nothing is lost.** No function a client can reach, no receiver count
   or rate, no measured figure gets worse. The stretch goal of more
   receivers is dropped.
2. **One block at a time.** Every stage ends with working images for both
   boards; the next starts from there.
3. **Each block is checked against the one it replaces.** Bit for bit
   where the arithmetic is kept; otherwise within a tolerance stated
   before the work and measured after.
4. **The same gates every stage** (below), on both images.
5. **The RTL is written for the device and for Quartus**, not bent to any
   tool's subset; subset gaps go to the toolchain as requests, and it
   rebuilds from the unchanged sources.
6. **Transmit work is tested keyed only with the board owner's go-ahead
   for each run**, the setup confirmed for that run (which Pi and board,
   dummy load or antenna, external amplifier in line or not).

## Gates for every stage

| Gate | What |
|---|---|
| Simulation | The block against the original in Icarus (`tools/sim.sh`), bit for bit or within the stated tolerance, at every rate and receiver count it serves; the image testbenches (`rpi4`, `rpi4tx`, `rpi5`) pass |
| Quartus | Ten seeds of each image (`rpi4-i2s`, `rpi5-pio`): every seed meets timing; logic, memory and multiplier use recorded against the stage before |
| Board, receive | `rbcat` at the most receivers each link carries per rate (frame rate exact, stream clean); FT8 over Protocol 1 and 2 with nothing lost; the loopback self-test (tone and image levels as before) |
| Board, transmit (stages that touch it) | Keyed runs into the dummy load, power and spectrum against the stage before; an on-air FT8 contact |
| Toolchain data | Every Quartus seed's placement, routing, paths and project kept and handed over with what the run was |

## Inventory: what is still Hermes-Lite 2

Measured in the Pi 5 image with the A+B filter (commit `0211dc3`, seed 1;
logic cells as the fitter reports them):

| Block | Logic cells | Registers | Memory, multipliers | Stage |
|---|---|---|---|---|
| Receivers' CIC decimators (`cic`, `varcic`, six receivers) | 11 035 | 10 438 | | 2 |
| TX CORDIC up-converter (`cpl_cordic`) | 1 769 | 1 050 | | 6 |
| TX CIC interpolator (`CicInterpM5`) | 1 018 | 977 | | 6 |
| Mixers and NCOs (`mix2`, `nco2`, three) | 1 046 | 929 | 6 M9K, 24 multiplier elements | 3 |
| `radio.v` itself: command decode, frequency calculation, RX sender, CW keyer, PTT and T/R timing | 702 | 419 | 8 multiplier elements (frequency) | 1, 4, 6 |
| FPGA-side VNA scanner (`vna_scanner`) | 369 | 219 | | 1 |
| TX interpolating FIR (`FirInterp8_1024`) | 182 | 173 | 3 M9K, 4 multiplier elements | 6 |
| Receive filter | (this project's since the A+B rework) | | | done |

## Stages

### 1. Take `radio.v` into the tree and strip what no client can reach

- Copy `radio.v` into `gateware/rtl/core/radio.sv` unchanged, with its
  authors' header, in its own commit; then apply the two patches this
  project carries (`hl2-conformance.patch`'s `radio.v` part,
  `fir-shared.patch`) as a second commit, so that the history shows the
  original and each change.
- Remove, in a third commit: the FPGA-side VNA scanner (the daemon and
  the SoapySDR module clear the VNA bit, so no client reaches it), the
  board-to-board link (master and slave paths, tied off in both tops),
  the envelope PWM outputs (unconnected), the DEBUGRX block and debug
  outputs, and their registers.
- Keep, pending the board owner: PureSignal's TX-into-receiver-1 path,
  the predistortion register, the CW keyer (used from the jack key).
- Acceptance: the gates above; about 370 logic cells fewer (the VNA
  scanner; the rest Quartus already removes); the register map the
  daemon uses unchanged.
- Done (commits 50d4a22, ad4726b, bfeb533), except the Pi 4 on the board:
  - `radio.sv` with the two patches builds the 0211dc3 image byte for
    byte (rpi5-pio, seed 1).
  - The stripped core against that version (`tools/sim.sh radioeq`):
    0 mismatches over 800 768 clocks, every output on every clock, with
    12 082 non-zero receive words and 142 606 non-zero DAC samples; the
    image testbenches pass.
  - Quartus: every seed of both images meets timing. Logic elements:
    rpi4-i2s 20 104 to 20 184 (before about 20 370 to 20 450), rpi5-pio
    19 538 to 19 632 (before 19 828): about 250 fewer, not 370. Pin 105
    strict -2.720 ns, as before.
  - Pi 5 (seed 1, sha256 107edd4d...): `rbcat` 384 ksps x 3, 192, 96 and
    48 ksps x 6 clean at the exact frame rate; FT8 over Protocol 1 12
    decodes, 24 260 packets, 0 lost, over Protocol 2 9 decodes, 12 096
    packets, 0 lost; loopback tone -18.7 dBFS, image -146.1 dBFS, image
    counters 0, as before.
  - Left: the Pi 4 image on the board (the Pi 4 is off). The VNA bit sent
    by `rbcat`'s raw commands now does nothing.

### 2. Receive CIC decimators

The largest block. Each receiver has a 3-stage CIC decimating by 5 (25-bit
accumulators) at 76.8 MS/s and a 5-stage variable CIC (decimating by 5 to
40, 43-bit accumulators) for I and for Q.

- 2a. The variable CIC shared by all receivers: after the first stage
  each receiver produces a sample every 5 clocks of 76.8 MHz (10 of
  153.6 MHz), so one engine can serve several receivers in turn, as the
  A+B filter does. Bit for bit the original.
- 2b. Register pruning (Hogenauer): each stage's width cut to what its
  error budget allows. Not bit for bit; the tolerance stated first (an
  error well below the present output rounding) and measured, with the
  passband, stopband and alias rejection at each rate (the audit of
  core-rework.md item (c)).
  Tolerance (board owner, 2026-11-17): the pruning error's variance at
  most a quarter of the 16-bit output rounding's (rms at most 0.144
  output LSB, measured before the output rounding): Hogenauer's pruning
  two bits tighter than his criterion (his criterion makes the pruning
  error equal to an output truncation one bit above the output's LSB).
  Estimated from the AD9866's SNR (63.4 dBFS) and the core's gains, not
  measured: at 48 ksps the ADC's noise at the CIC output is about 0.58
  LSB rms a component, the output rounding 0.29 LSB (already about 1 dB
  of added noise in the original), and this pruning adds about 0.2 dB
  more; at 384 ksps under 0.1 dB. To be confirmed by the receive noise
  floor on the board before and after. Widths (bits, of 43): integrators
  43, 37, 33, 29, 25, each taking the stage before's value rounded (an
  integrator sums any bias; truncating left 0.38 LSB of offset at
  decimation 40); combs 23, 22, 21, 20, 20, truncated. The input is
  shifted left by 15, 10, 5 or 0 bits for decimation 5, 10, 20 or 40,
  which puts the output at the top for every rate (exactly the same
  bits) so that one set of widths, worked out for decimation 40, serves
  all. Measured against the exact 2a block (six receivers, tones and
  noise, 24 000 values a decimation): error rms 0.093 LSB at decimation
  40, 0.072 to 0.074 at 20, 10 and 5; mean under 0.0001 LSB; worst 0.36
  LSB.
- 2c. The first stage, which runs at the full sample rate for every
  receiver and cannot be shared, pruned the same way: combs 21, 20, 19
  bits of 25, truncated; the integrators keep all 25 (pruning them drops
  one or two bits a stage, whose rounding is biased by a quarter or an
  eighth of a step, which they sum: 0.14 output LSB of offset measured);
  the output rounded halves to even (the last comb keeps three bits below
  the output, so halves up would leave a 1/16 LSB bias, 0.047 LSB
  measured). Measured with 2b against the exact 2a block (24 000 values
  a decimation): error rms 0.079 to 0.097 LSB, mean about 0.001 LSB,
  worst 0.50 LSB; the first CIC alone 0.071 LSB rms.
- Estimate, not measured: the CIC logic about halved.

### 3. Mixers and NCOs

Sine and cosine tables feeding multipliers; one `mix2` serves two
receivers. Their table-to-multiplier paths are the worst internal paths
on the 153.6 MHz clock now (+0.24 to +0.29 ns), and `tx_sync` into the
phase accumulators missed once in the v0.6.0 baseline.

- Registered table outputs and multiplier inputs, as in the receive
  filter; phase accumulators reset from a registered strobe.
- Reference: bit for bit the original mixers.
- Spurs measured (the audit's NCO item) before and after.

### 4. Control: a register map for the daemon

- The gateware takes NCO phase words, not frequencies in Hz, removing the
  in-FPGA frequency multiply (`cmd_data * M2 + M3`, the 76.8 MHz clock's
  worst internal path); the daemon and the SoapySDR module compute them
  with the board's frequency correction.
- Command decode rewritten for the registers the daemon sends, versioned
  (the gateware's version and capabilities registers say which map it
  has; a mismatch is refused by the driver).
- Driver, daemon and SoapySDR module change with it: this stage is one
  release across all components, under one version number.
- Clients see no change: the daemon still speaks Protocol 1 and 2.

### 5. Receive sample path

The sender that hands every receiver's sample to the transport on
receiver 0's strobe, rewritten to the shared filter's output (one strobe
for all receivers by design) and the transport's interface.

### 6. Transmit chain

The riskiest stage: mistakes put spurs on the air.

- 6a. The TX interpolating FIR (`FirInterp8_1024`): symmetric, so it
  folds as the receive filter did; bit for bit or within a stated
  tolerance.
- 6b. The CIC interpolator (`CicInterpM5`), pruned.
- 6c. The CORDIC up-converter: pipelined, its spurs measured against the
  original's.
- 6d. CW keyer envelope, PTT hang time, T/R and PA sequencing: the same
  timings, every path that can assert PTT under a watchdog with a test
  that proves the fail-safe clears it.
- Acceptance adds, per sub-stage: loopback tone and image levels; keyed
  runs into the dummy load (power, and the spectrum where the HackRF can
  measure it safely) against the stage before; an on-air FT8 contact.

### 7. The shell becomes ours

- `radio.sv` is now only this project's modules: rewrite it as the core's
  own top, named and laid out as the rest of `rtl/`.
- The build no longer unpacks the Hermes-Lite 2 archive. The archive
  stays in the tree as the reference the simulations compare against,
  and its credits stay in the documentation.

### 8. Our own filter coefficients (optional)

The receive and transmit filters still use the Hermes-Lite 2 project's
coefficients (by James Ahlstrom N2ADR and Phil Harman VK6APH). For
components wholly this project's, design filters to the same or a
tighter specification with this project's own tool, written in C++ (no
Python in the repository), and measure the response against the
original's.

## Alongside, not part of the takeover

- Pin paths: the ADC capture (`ad_rx` into its input register, the worst
  `clk[1]` path on every seed, +0.008 to +0.018 ns) and TX bit 4 (pin 105,
  -2.7 ns under the strict constraint). Remedy: the capture and output
  clocks' phase, or the I/O delay chains. Needs board time.
- What stays the device's: the PLL instance and how memories and
  multipliers are inferred. Our own toolchain supports them; they are not
  taken over.

## Order and why

Stage 1 first: it is small, removes dead logic, and gives the later stages
their shell in the tree. Stage 2 next: the largest gain, receive only, low
risk. Stages 3 to 5 in order of risk to receive. Stage 6 last of the
blocks, with the board owner, since only it can put a fault on the air.
The order of stages 2 to 5 can follow what our own toolchain most needs
next, where that does not delay the size gain of stage 2; it is asked at
each stage.

## Risks

- **RF performance.** The core's chain is proven on air. Each replacement
  is measured against it, not assumed equal.
- **Effort.** The receive filter took a day and five rounds of timing
  fixes in Quartus; the whole takeover is several weeks.
- **One release crossing driver, daemon and gateware** (stage 4): the
  register map change needs all of them together.
