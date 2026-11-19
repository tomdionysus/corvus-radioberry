# Taking over the radio core, block by block

The gateware wraps the Hermes-Lite 2 radio core. Everything around it is
this project's: the Pi transport (I2S on a Pi 4, RP1 PIO on a Pi 5), the
framed SPI command protocol, the AD9866 start-up sequencer, the keying
watchdog and PA gating. This plan replaces the core one block at a time
until no Hermes-Lite 2 module is left and the core is a set of this
project's own components.

## Why

- **Size and margin.** The core's datapaths ran at full width for every
  receiver; the receivers' CIC decimators alone were 45% of the device.
- **Our own tools.** Blocks written for the device and for a young
  synthesis, placement and routing flow: registered, pipelined, no
  vendor-specific inference tricks, each with its own testbench.
- **Only what the product uses.** Features no client can reach are not
  carried.
- **Work done where it is cheap.** What is one instruction on the Pi and
  a wide multiplier in the FPGA (stage 4) belongs on the Pi.
- **A varied, verified diet for our own toolchain.** Each stage gives it a
  new design shape with a reference, Quartus fits that pass and fail, and
  a bitstream proven on the board.

## Principles

1. **Nothing is lost.** No function a client can reach, no receiver count
   or rate, no measured figure gets worse.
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
| Simulation | The block against the one it replaces in Icarus (`tools/sim.sh`, on a build Pi with `SIM_LOCAL=1`), bit for bit or within the stated tolerance; the radio-level comparison against the stage before (`radioeq`); the image testbenches (`rpi4`, `rpi4tx`, `rpi5`) |
| Quartus | Ten seeds of each image (`rpi4-i2s`, `rpi5-pio`): every seed meets timing; logic, memory and multiplier use recorded against the stage before |
| Board, receive | On the Pi 5: `rbcat` at the most receivers the link carries per rate (frame rate exact, stream clean); FT8 over Protocol 1 and 2 with nothing lost. The Pi 4 at the release gate, not at every stage (board owner) |
| Board, transmit (stages that touch it) | The loopback self-test (tone and image levels as before); keyed runs into the dummy load, power and spectrum against the stage before; an on-air FT8 contact |
| Toolchain data | Every Quartus seed's placement, routing, paths and project kept and handed over with what the run was |

## Where it stands

Branch `item/gateware-core`. Logic elements as the fitter reports them,
ten seeds of each image; every seed of both images meets timing at the
last commit.

| Stage | Commit | rpi5-pio | rpi4-i2s |
|---|---|---|---|
| Before (the shared receive filter) | `0211dc3` | 19 828 (one seed) | 20 371 to 20 451 |
| 1. `radio.v` in the tree, the unreachable removed | `bfeb533` | 19 538 to 19 632 | 20 104 to 20 184 |
| 2. Receive CIC decimators | `19c1441` | 14 684 to 14 751 | 15 259 to 15 299 |
| 3. Mixers and NCOs | `c653e37` | 14 647 to 14 720 | 15 192 to 15 276 |
| 5. Receive sender; 6b. TX CIC interpolator | `1b9d8bd` | 14 524 to 14 584 | 15 087 to 15 128 |
| Variable CIC output rounded halves to even (no DC offset) | `6c11187` | 14 521 to 14 613 | 15 112 to 15 198 |
| 6a. TX interpolating FIR | `72da3fe` | 14 549 to 14 624 | 15 169 to 15 176 (seeds 1-2; sweep stopped, superseded by 6c) |
| 6c. TX up-converter (multiplier mixer, dither) in place of the CORDIC | `b338416` | 13 226 to 13 278 | 13 814 to 13 868 |

What each stage did and measured is in [COMPLETED.md](COMPLETED.md)
(2026-11-18). On the board, the Pi 5 has received with the stage 1 image
and with the stage 2 and stage 3 cores as our own toolchain built them
(`rbcat` clean at every rate, FT8 over Protocol 1 and 2 with nothing
lost), and with the 6b, DC-fix and 6a images from Quartus (the same, and
the loopback tone at -18.7 dBFS each time). The Miach session has gated
every commit to `72da3fe` as equivalent to its source.

Still Hermes-Lite 2 (cells measured at `0211dc3`, seed 1):

| Block | Logic cells | Memory, multipliers | Stage |
|---|---|---|---|
| TX CORDIC up-converter (`cpl_cordic`, `cordic`) | 1 769 | | 6 |
| `radio.sv`'s own logic: command decode, frequency calculation, CW keyer, PTT and T/R timing | about 600 | 8 multiplier elements (frequency) | 4, 6, 7 |

## Left over from finished stages

- Stage 2's tolerance, confirmed on the board: the receive noise floor at
  each rate with the receive input on the dummy load and the LNA at its
  lowest, stage 1's image against the current one. The estimate is about
  0.2 dB more noise at 48 ksps and under 0.1 dB at 384 ksps. Needs the
  board on the dummy load.
- Kept in the core pending the board owner: PureSignal's
  TX-into-receiver-1 path, the predistortion build and its register.
- `rbcat`'s raw commands can still send the VNA bit; it does nothing.

## Stages to come

### 4. The frequency calculation in the kernel driver

A client's frequency in Hz becomes the NCO's phase word (the step of its
32-bit phase each 76.8 MHz clock) by

    phase = (Hz * 1876499845 + 2^24) >> 25

which the core computes in the FPGA: a 32 x 32 bit multiplier (8
multiplier elements), a three-clock wait in the command state machine,
and the 76.8 MHz clock's worst internal path, for a sum the Pi does in a
few instructions a few times a second.

- The driver, which every command passes through, computes the phase
  word (the same integer formula, 64-bit, no floating point) for the
  frequency addresses (0x01 to 0x08, 0x12 to 0x16) and sends it in place
  of the frequency. The gateware stores it: the multiplier, the wait and
  the path go.
- The daemon and the SoapySDR module do not change: they send Hz, the
  daemon after its frequency correction, as now. Clients see nothing.
- The image says which it expects (a bit of its capabilities register);
  the driver converts only for an image that says phase words, so an
  older image still works with the new driver. A new image under an old
  driver would tune wrong: the driver and the images ship together, in
  one release under one version number.
- Checks: the driver's formula against the core's for every frequency of
  a sweep and random ones, in the driver's unit tests (bit for bit); the
  radio core against the stage before with the testbench sending phase
  words, every output on every clock; the gates above; on the board, the
  receivers and the transmitter on frequency (FT8 decodes; the loopback
  tone where it was).
- To do when a release is cut from this branch, not before.

### 5. Receive sample path

Done (`1b4db11`): `rtl/core/rx_sender.sv`, bit for bit.

### 6. Transmit chain

The largest blocks left, and the riskiest: mistakes put spurs on the air.

- 6a. Done (`72da3fe`): `rtl/core/tx_fir.sv`, bit for bit
  (`tools/sim.sh txfireq`, 9.6M clocks; radioeq 0 mismatches); its
  coefficients are symmetric, so half are stored (one M9K fewer). Pi 5:
  loopback -18.7 dBFS, `rbcat` clean, FT8 0 lost. To finish: the
  `sweep-stage6a-*` results into the table, and tell the Miach session
  they are complete.
- 6b. Done (`1b9d8bd`): `rtl/core/tx_cic.sv`, each stage only as wide
  as its growth, bit for bit; loopback on the Pi 5 as before.
- 6c. Done (`b338416`); sweeps in the table above, all 20 seeds meet
  timing (worst slack always the ADC input registers, +0.008 to +0.018 ns,
  pin-limited as before); the Miach session gated every seed it has
  timed so far (bitstream byte-identical; its slack model is 20-25 ps more
  pessimistic than Quartus on two ADC inputs and 110-170 ps on the Pi 4's
  76.8 MHz command paths, under investigation there). Every 6c seed also
  kept the timing analyser's full dump for Miach (`sta_paths.tar.gz`).
  The board owner chose to replace the CORDIC
  (`cpl_cordic`, about 1 770 cells) with a multiplier mixer and a proper
  output stage; not bit for bit, measured instead. Built, not yet wired
  in: `rtl/core/tx_upconv.sv` (the original's NCO; `sincos.sv` tables;
  I cos - Q sin; a level product matching the CORDIC path's gain; 12-bit
  rounding, saturation, and a triangular dither from a 32-bit LFSR stepped
  16 times a clock, +-1 LSB, switched on or off while running by a
  `dither` input, so a control register can turn it off later without
  changing the module). `tools/sim.sh txupconv` runs the
  original and the new without and with dither on six cases and writes
  the DAC words; the spectra come from a local analysis tool (not in the
  repository: `local/gateware/specan.py`, 7-term Blackman-Harris).
  Measured (worst spur 0 to 38.4 MHz, dBc; original / new / new with
  dither): 14.074 MHz at -1 dBFS -101.1 / -99.5 / -104.4; at -20 dBFS
  -75.5 / -73.7 / -84.8; 7.074 MHz -96.3 / -94.1 / -104.5; 28.074 MHz
  -97.0 / -94.4 / -103.4. Level within 0.002 % RMS of the original. DC
  -66 / -83 / -83 dBFS. SNR+D at -1 dBFS 73.1 / 73.0 / 68.3 dB (dither
  raises the floor about 10 dB, to -117.7 dBFS per 293 Hz bin). Beyond
  the 12-bit range the original wraps (strongest output at 34.6 MHz),
  the new saturates (carrier strongest, clipping products -21 dBc).
  Against the AD9866 datasheet (TxDAC SNR 69.8 dBc typ over 100 MHz, THD
  -79 dBc typ, SFDR 81 typ / 68.5 min; 5 MHz, 4x, 200 MHz, not our
  conditions): per hertz the dither floor is about 6 dB above the DAC's
  typical floor (-144.1 against -149.8 dBc/Hz; without dither -148.8); at
  full drive the DAC's own harmonics dominate the digital spurs either
  way; at low drive the dither's spur gain is real. Decision (board
  owner, 2026-11-18): dither ON (+-1 LSB), off possible later through
  the input. Smaller dithers were simulated and rejected (worst spur at
  -20 dBFS / floor per Hz above the DAC's: +-1 LSB -84.8 / +5.7 dB;
  +-1/2 -81.7 / +2.7; +-1/4 -76.5 / +1.5; off -73.7 / -1.0): not worth
  a level control. Wired in place of `cpl_cordic` for LRDATA 0 (both
  images; the CW envelope and PureSignal's DAC tap take its output; the
  unbuilt predistortion path keeps the CORDIC, which it needs for Q);
  `cpl_cordic.v` out of both projects. `radioeq` with `TX_NEW=1` against
  `03b5706` compares every output but the DAC words, PureSignal off:
  0 mismatches over 800 768 clocks (`b338416`). Pi 5, rpi5-pio seed 1 of
  `b338416` (sha256 f48458b9...): `rbcat` clean, FT8 P1 15 / P2 8 decodes
  0 lost; loopback tone -18.7 dBFS, image -144.3, carrier -131.3, -3 kHz
  -128.0 dBFS (6b's image: -147.8 / -118.9 / -124.2), 0 underruns,
  overflows or gaps; one run each. Keyed into the dummy load through the
  Micro50 (drive 128, +1 kHz at 0.8 FS, 3 s, PA enable clear; owner's
  meter): packaged 0.6.1 image 12 W, this image 13 W; our RX tone -48.6
  / -48.5 dBFS. On air (board owner, 40 m FT8, piHPSDR + WSJT-X, P2,
  drive 129): 13 transmissions, 0 blocks dropped, image counters clean;
  spotted by 7 stations in 5 countries (-13 to -21 dB); HA1BF answered
  but did not decode the reports; the owner accepted it as heard on air.
  Then sweeps, the Pi 5 loopback and receive tests, then
  keyed runs into the dummy load with the owner's meter and the HackRF
  (old image against new, his go-ahead per run), then an FT8 contact.
- 6d. CW keyer envelope, PTT hang time, T/R and PA sequencing: the same
  timings, every path that can assert PTT under a watchdog with a test
  that proves the fail-safe clears it.
  Desk review (2026-11-18, from the source; nothing measured):
  - Software PTT reaches the core only through KEYING (PTT + permission),
    which the keying watchdog clears after about 1 s without a rewrite;
    the core's own exits (hang time, saturated hang 31 = stay keyed until
    software PTT drops) all follow from that, so this path is covered.
  - The jack's key (tip) and PTT (ring) are NOT under KEYING or the
    watchdog: debounced, they key the core (`ext_keydown`, `ext_ptt`;
    gated only by TX and the TxDAC being ready), power the TxDAC
    (`tx_power`) and set the AD9866 transmit gain to the client's drive
    (`tx_code` follows `txon`). Only the PA lines need permission and PA
    allowed. A held jack line (a stuck key, a shorted plug) keeps the
    AD9866 transmitting for as long as it is held. Where that RF goes with
    the T/R line low is a hardware question, not checked. The existing
    test (rbv_rpi4tx_tb) asserts this behaviour as Hermes-Lite 2's.
  - CW envelope: a linear ramp, one step a clock to 0x4d800, about 4.1 ms
    up and down (`tx_cwlevel`); a raised-cosine shape would narrow the key
    clicks. A choice for the board owner, not done.
  - Proposed: the jack inputs key only with a permission (a KEYING-like
    bit, under the same watchdog or its own), a jack-PTT time limit, and
    a simulation of the real core with the top proving every keying path
    (software PTT, jack key, jack PTT, CW hang, saturated PTT hang) clears
    when its permission or the watchdog drops.
  Decisions (board owner, 2026-11-19):
  - The jack's key and PTT key only with the TX permission bit (KEYING
    bit 1), so the keying watchdog covers them. The daemon gets a config
    option `jack_keying` (default false): with it and `allow_tx`, the
    daemon holds the permission bit (never PTT) while it runs; the
    driver's keepalive keeps it alive. Off, the jack keys only while a
    client has MOX granted.
  - CW envelope: raised cosine, the same rise and fall time, measured in
    simulation (click spectra, old against new) before it goes in.
  - Build the fail-safe simulation (real core plus top, every keying
    path cleared by its permission and by the watchdog).
  Built (simulated, not on the board):
  - Both tops: the jack's key and PTT pass only with KEYING bit 1.
    `tools/sim.sh rpi4tx` checks: jack PTT without permission leaves the
    core idle and the TxDAC off; with permission it keys; the watchdog
    stops it. rpi4tx, rpi4 and rpi5 PASS.
  - `rtl/core/cw_shape.sv`: the raised cosine (the NCO table over half a
    turn, one multiplier for the angle, one for the peak), fed the level
    counter only in CWTX. `tools/sim.sh cwshape`: within 1.3 LSB of the
    ideal curve, peak 19 839 (the line's 19 840), back to 0. Click
    spectra of one element (4.1 ms ramps, 5 ms held; local tool
    clickspec.c, exact DFT), dB under the 0 Hz level, straight / raised
    cosine: 500 Hz -53.2 / -47.6, 1 kHz -67.1 / -74.3, 2 kHz -68.6 /
    -89.8, 5 kHz -81.9 / -114.6, 10 kHz -94.0 / -129.2; above -60 dB to
    1 575 / 725 Hz, above -80 dB to 4 975 / 1 700 Hz.
  - radioeq TX_NEW against `b338416`: 0 mismatches (DAC words not
    compared; CW's differ by design).
  Left: the daemon's `jack_keying` option (the permission bit only while
  a client owns the radio, since run, which the jack also needs, is set
  only then), the fail-safe simulation, sweeps, board tests and keyed
  CW runs with the owner.
- Acceptance adds, per sub-stage: loopback tone and image levels; keyed
  runs into the dummy load (power, and the spectrum where the HackRF can
  measure it safely) against the stage before; an on-air FT8 contact.

### 7. The shell becomes ours

- `radio.sv` is now only this project's modules: rewrite it as the core's
  own top, named and laid out as the rest of `rtl/`, its command decode
  for the registers the driver sends.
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
  153.6 MHz path on every seed, +0.008 to +0.018 ns) and TX bit 4 (pin
  105, -2.7 ns under the strict constraint). Remedy: the capture and
  output clocks' phase, or the I/O delay chains. Needs board time.
- What stays the device's: the PLL instance and how memories and
  multipliers are inferred. Our own toolchain supports them; they are not
  taken over.
- An image built with no vendor tool at all is our own toolchain's goal,
  not this plan's; its images of each stage's core are tested on the
  board as they come (receive only).

## Order

The board owner chooses the next stage. Stage 6 has the most left to
gain and needs him for the keyed runs. Stage 4 waits for a release.
Stage 5 is small and can go at any time. Stage 7 follows 4, 5 and 6.

## Risks

- **RF performance.** The core's chain is proven on air. Each replacement
  is measured against it, not assumed equal.
- **Transmit.** Stage 6 is the first that can put a fault on the air.
- **A release crossing driver and gateware** (stage 4): the two must ship
  together.
