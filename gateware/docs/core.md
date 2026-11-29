# Radio core

`rtl/core/rbv_core.sv` and its blocks: up to six receivers and one
transmitter between the AD9866's 12-bit converters and the image's links
to the Pi. Both images build the same core. Its registers (0x20 up) are
in [interfaces.md](interfaces.md); the driver turns the Hermes-Lite 2
commands clients send into them (`rb_hl2_translate()` in
[rb_frame.h](../../driver/kernel/rb_frame.h)).

Each block was written against the Hermes-Lite 2 block it replaced and is
simulated against it ([tools/sim.sh](../tools/sim.sh)): bit for bit where
the arithmetic is kept, otherwise within the tolerance stated below. From
the Hermes-Lite 2 archive the images contain only data: the NCO's coarse
sine table and the receive and transmit filters' coefficients
([provenance.md](provenance.md)).

## Clocks

The radio clock is 76.8 MHz (the AD9866's CLKOUT1 once the AD9866 is set
up); the shared blocks run on a 153.6 MHz PLL output with its edges
aligned. The ADC's input registers take their own 153.6 MHz PLL output,
about 102 ps later, which centres the capture in the window the
constraints give it (+0.109 ns setup slow model, +0.174 ns hold fast
model).

## Receive

| Stage | Block | Rate out at 48 / 96 / 192 / 384 ksps |
|---|---|---|
| Mixer and NCO, two receivers a mixer on alternate 153.6 MHz clocks | `mix2.sv`, `sincos.sv` | 76.8 MHz |
| First CIC, 3 stages, decimating by 5 | `rx_cic_int.sv` | 15.36 MHz |
| Variable CIC, 5 stages, decimating by 40 / 20 / 10 / 5: integrators per receiver, combs shared by all | `rx_cic_int.sv`, `rx_varcomb.sv` | 384 / 768 / 1 536 / 3 072 kHz |
| 976-tap low-pass, decimating by 8, shared by all receivers | `firsharedfold.sv` | 48 / 96 / 192 / 384 kHz |
| Sender: every receiver's I and Q to the link on the filter's strobe | `rx_sender.sv` | |

All receivers run at one rate. The NCO's phase step is computed in the
driver: `(Hz * 1876499845 + 2^24) >> 25`.

- **CICs.** The registers are pruned (Hogenauer) so that the pruning
  error's variance is at most a quarter of the 16-bit output rounding's.
  The variable CIC's input is shifted by the decimation, so one set of
  widths serves every rate: integrators 43, 37, 33, 29 and 25 bits with
  rounded inputs, combs 23, 22, 21, 20 and 20. The first CIC keeps its
  integrators whole, its combs 21, 20 and 19 bits. Outputs round halves
  to even: no DC offset. Against the exact CICs (`tools/sim.sh cicprune`)
  the error is 0.079 to 0.097 output LSB rms, mean about 0.001 LSB.
- **Filter.** The coefficients are symmetric (`h[n] = h[975 - n]`), so
  the two samples that share one are added first and multiplied once.
  Samples are kept in eight memories, one per index class (mod 8), each
  holding every receiver's last 128 samples of its class; four lanes make
  one product for I and one for Q each, 8 multipliers in all. A receiver
  takes 122 cycles of the 153.6 MHz clock: three receivers at 384 ksps
  take about 386 of the 400 cycles between outputs, six at 192 ksps about
  752 of 800, the most either link carries. A group that arrives while
  the last is still being summed is dropped. Its output differs from the
  Hermes-Lite 2 filter's (which rounds each of 976 products) in the
  lowest bits: -118.2 dBFS rms, worst sample -106.7 dBFS. `firfold.sv`,
  one receiver's folded filter, is the simulation reference it matches
  bit for bit (`tools/sim.sh firsharedfold`).
- **Response**, computed from the design (both CICs and the filter's
  coefficients), the same at every rate in proportion to it: passband
  within -0.17 to +0.08 dB to 0.4 of the output rate, -3 dB at 0.49;
  anything that aliases into that passband at least 88.4 dB down. The band
  from 0.45 to 0.5 of the rate takes aliases from just above 0.5 at -13 dB
  (the filter's transition). Not measured on the board.
- **Filter memories.** Each sample memory is 768 x 32 (six receivers),
  read through two registers inside `fir_sdpram.sv` and one after it. On
  the 10CL025 Quartus builds each from four memory blocks, split by
  width. `FIR_MAX_DEPTH 256` (the CL016 build) splits each by depth into
  three, eight blocks fewer ([cl016.md](cl016.md)).

## Transmit

48 ksps I/Q from the link (I in 31..16, Q in 15..0):

| Stage | Block |
|---|---|
| 1024-tap low-pass interpolating by 8 to 384 ksps, polyphase, half the symmetric coefficients stored; bit for bit the Hermes-Lite 2 filter | `tx_fir.sv` |
| CIC interpolating by 200 to 76.8 MHz, five stages, each as wide as it grows, comb state in a memory block; bit for bit the Hermes-Lite 2 CIC | `tx_cic.sv` |
| Up-converter: the NCO, a multiplier mixer, the level, rounding, a +-1 LSB triangular dither and saturation to the DAC's 12 bits | `tx_upconv.sv` |

Up-converter, simulated (`tools/sim.sh txupconv`), worst spur from 0 to
38.4 MHz at 14.074 MHz: -104.4 dBc at -1 dBFS, -84.8 dBc at -20 dBFS
(the Hermes-Lite 2 CORDIC: -101.1 and -75.5). Level within 0.002 % of the
CORDIC's. A one-bit input turns the dither off. Not measured on the
board.

## Keying

One state machine, with the Hermes-Lite 2 core's states and timings:

- Software PTT (KEYING, with the samples' PTT flag) waits the TX start
  latency so the FIFO fills, sends the samples, and holds for the PTT
  hang time after the flag drops. Hang 31 holds until PTT drops.
- The jack's key sends CW: a raised-cosine envelope (`cw_shape.sv`)
  4.1 ms up and down, then the CW hang time. One element's spectrum is
  above -80 dB of the carrier to 1.7 kHz from it (simulated).
- The jack's PTT keys without samples.
- Run clear stops everything. The image gates every keying input with
  the transmit permission and its one-second watchdog;
  `tools/sim.sh failsafe` stops the host under each path and checks the
  core idle, the PA lines low and the AD9866's transmit path off.

Not carried: PureSignal, predistortion, CW from the samples' low bits
(CWX), the VNA scanner.

## Size and timing

Release images (10CL025), three seeds each: `rpi5-pio` 13 267 to 13 349
logic elements, `rpi4-i2s` 13 936 to 13 961, both 72 of 132 multiplier
elements and 58 of 66 memory blocks. Every clock meets setup and hold at
every corner; the 153.6 MHz clock has +0.62 ns. The CL016 figures are in
[cl016.md](cl016.md).

## Writing RTL for it

- Plain inferred RTL: memories with one clock, one write and a registered
  read (`fir_sdpram.sv`); multipliers from `*` with registers on both
  operands and on the product. The PLL is the one vendor block.
- No adder in the same cycle as a multiply; no long `if` / `else if`
  chain feeding a clock enable in the cycle it is computed.
- Every register has a reset or an initial value; no latches; one clock
  in each `always` block; synchronous resets.
- A memory's output goes through a register before any logic.
- A change is simulated against the block before it (`tools/sim.sh
  corecmp` compares the whole core with the Hermes-Lite 2 based core, or
  another revision, every output on every clock), swept over three seeds
  of each image, and checked on the board (receive; transmit loopback;
  keyed runs only with the board owner's go-ahead).
