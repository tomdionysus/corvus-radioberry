# The board

What is known about the RadioBerry boards in hand: the chips, the wiring
between them and the Pi, and the AD9866's behaviour. The boards are
unbranded, carry no revision marking and are taken to be clones of the
RadioBerry 2.x, each with the PA5W V2 amplifier board
([PA5W V2](../../docs/pa.md)). The pins each image uses are in
[interfaces.md](interfaces.md).

Every statement carries one of three grades:

| Grade | Meaning |
|---|---|
| proven | Measured, or a function seen working on the hardware that cannot work unless the statement is true |
| source | Read from gateware source, not exercised or observed |
| schematic | From the original RadioBerry 2.x beta5 schematic only. The boards are not known to follow it |

The measurements were made on the development boards, with this
project's images, the link test image ([rtl/linktest](../rtl/linktest),
[linktest-results.md](linktest-results.md)) and the Hermes-Lite 2 based
image the boards came with. They have not been repeated on every board.

## 1. Chips

| Statement | Grade |
|---|---|
| The FPGA configures by passive serial from the Pi with an image built for the 10CL025YE144C8G: CONF_DONE rises and nSTATUS stays high. An image built for the 10CL016 leaves CONF_DONE low, with nSTATUS high to the end | proven |
| The FPGA has no configuration memory in use: the Pi loads it at every driver probe | proven |
| Its pin numbers match the 144-pin package | proven |
| Block RAM and the embedded multipliers work (self-test: 0 errors over 1024 x 18 bits and 65 536 products) | proven |
| The converter is an AD9866 in its full-duplex interface mode: 12-bit receive and transmit samples, each as two 6-bit halves, 76.8 Msps once set up; its registers read back the datasheet's reset values | proven |
| Nothing answers on the Pi's I2C bus 1, on the RadioBerry or the PA board | proven |

The chip markings have not been read. A 10CL025 bitstream configuring
proves bitstream compatibility, not the part number printed on the chip.

## 2. Supply and RF path

From the schematic only: 5 V from the Pi header into linear regulators for
3.3 V (FPGA I/O), 3.3 V (AD9866), 2.5 V and 1.2 V; receive from an SMA
through a 35 MHz low-pass filter and an 8:1 transformer to the AD9866;
transmit from one AD9866 output pair through a 1:1 transformer and a
50 MHz low-pass filter to an SMA; the AD9866's gain pins tied to ground
(gain by serial port only); the FPGA's MSEL pins tied to ground.

## 3. Raspberry Pi header to FPGA

All 3.3 V signalling. Every wire below was driven from the Pi and read by
the FPGA, then driven by the FPGA and read by the Pi (proven), except
where noted.

| Pi GPIO | Header pin | FPGA pin | Notes |
|---|---|---|---|
| 4 | 7 | 55 | dedicated clock input: Pi to FPGA only |
| 5 | 29 | 32 | |
| 6 | 31 | 54 | dedicated clock input: Pi to FPGA only |
| 7 | 26 | 50 | SPI CE1 |
| 8 | 24 | 51 | SPI CE0 |
| 9 | 21 | 59 | SPI MISO, released by the FPGA while CE0 is high |
| 10 | 19 | 60 | SPI MOSI |
| 11 | 23 | 58 | SPI clock |
| 12 | 32 | 49 | |
| 13 | 33 | 13 | DATA0 during configuration, general I/O after |
| 16 | 36 | 46 | |
| 17 | 11 | 113 | |
| 18 | 12 | 33 | |
| 19 | 35 | 44 | |
| 20 | 38 | 43 | |
| 21 | 40 | 42 | |
| 23 | 16 | 39 | |
| 24 | 18 | 12 | DCLK: reserved by the fitter in passive serial mode, not available to a design |
| 25 | 22 | 31 | |
| 22 | 15 | 92 | CONF_DONE, FPGA to Pi |
| 26 | 37 | 9 | nSTATUS, FPGA to Pi |
| 27 | 13 | 14 | nCONFIG, Pi to FPGA |

- The configuration lines' functions are proven by configuration
  working; their FPGA pin numbers, except 13, are from the schematic.
- The build tool lists FPGA pins 22 to 25, 52 to 55, 88 to 91 and 126 to
  129 as dedicated clock inputs.
- FPGA pins 6, 7, 8, 10, 11, 28 and 112 follow no header GPIO tested.
  Header pins 8, 10, 27 and 28 are unconnected (schematic).
- Configuration is passive serial, least significant bit first. FPGA pins
  a design does not use are inputs with weak pull-ups.

## 4. FPGA to AD9866

| Signal | FPGA pin | Direction | Grade |
|---|---|---|---|
| CLKOUT1, the radio clock | 53 (and 69) | to FPGA | proven |
| RX data bits 0 to 5 | 80, 83, 85, 86, 87, 98 | to FPGA | proven: every pin and all twelve sample bits toggle |
| RX sync | 77 | to FPGA | proven |
| RX clock (RXCLK, twice CLKOUT1) | 71 | to FPGA | proven; not a dedicated clock input, unused |
| TX data bits 0 to 5 | 99, 100, 101, 103, 105, 106 | to AD9866 | proven as a bus |
| TX sync | 76 | to AD9866 | proven |
| TX quiet, active low | 72 | to AD9866 | source |
| Serial enable, active low | 65 | to AD9866 | proven |
| Serial clock | 66 | to AD9866 | proven |
| Serial data (SDIO), both directions | 68 | both | proven |
| Serial data out (SDO) | 67 | to FPGA | stays high; the chip is not switched to use it |
| MODE | 111 | to AD9866 | proven: low gives the half-duplex reset values, high full duplex |
| Reset, active low | 114 | to AD9866 | proven |

- Data interface, both directions in the FPGA at 153.6 MHz, twice
  CLKOUT1. Receive: each 12-bit sample arrives as two 6-bit halves; the
  half with RX sync high is the low half. Transmit: the low half goes with
  TX sync high, the high half with TX sync low.
- Receive timing, from a raw capture of 2048 half-samples at both clock
  edges: the data changes before the falling edge and RX sync after it,
  up to about 3 ns later; at the rising edge both are settled. Data and RX
  sync must both be captured in the I/O-cell registers; RX sync through
  fabric routing paired the halves wrongly. The images capture the bus on
  a second 153.6 MHz PLL output about 102 ps later than the core's, which
  centres it in the window the constraints give (+0.109 ns setup slow
  model, +0.174 ns hold fast model).
- Pin 105 (TX bit 4) has a slow output buffer: 5.43 ns in the slow timing
  model and 3.16 ns in the fast on the 10CL025, against 2.65 and 1.47 ns
  for the other TX pins. The AD9866 needs each TX half 2.5 ns before the
  153.6 MHz edge and 1.5 ns after. The pins run at 2 mA, the only drive
  3.3-V LVCMOS offers, at the fastest slew rate. No launch phase serves:
  setup needs bit 4 at least 2.72 ns earlier, the datasheet's hold allows
  at most about 1.7. The constraints relax that one path to
  `set_max_delay 10`, as the Hermes-Lite 2 constraints do; both boards
  transmit with it, keyed and on air, and the board owner keeps it.
  `tools/worst.sh` prints every TX pin's strict setup (slow model) and
  its hold under the datasheet's 1.5 ns (fast model) on every build.
  Suspect this pin first if transmitted samples show errors in bit 4 or
  bit 10. On the 10CL016, pin 100 (TX bit 1) is slow as well
  ([cl016.md](cl016.md)).
- Receive samples with the antenna port on a dummy load and the lowest
  receive gain span about -330 to 290 counts, about 13 counts above zero.
  Receive gain register 0x09 at 0x5f and 0x7f drives the samples to both
  ends of the range; which part of the input path saturates is not
  established.

## 5. AD9866 serial port

- Frame: an 8-bit instruction (read bit, two bits of byte count less
  one, five address bits), then one data byte, most significant bit
  first, three-wire, serial enable low for the frame. Reads answer on
  SDIO when the FPGA releases it for the data byte. A write then a read
  returns the value written.
- Reset values read before anything is written, the datasheet's for
  MODE = 1 (full duplex) and CONFIG = 0 (the CONFIG pin is held low on the
  board):

  | Register | Value | Register | Value |
  |---|---|---|---|
  | 0x00 | 0x00 | 0x0a | 0x7f |
  | 0x01 | 0x00 | 0x0b | 0x24 |
  | 0x02 | 0x7f | 0x0c | 0x41 |
  | 0x03 | 0xff | 0x0d | 0x01 |
  | 0x04 | 0x01 | 0x0e, 0x0f | 0x00 |
  | 0x05 | 0x00 | 0x10 | 0x44 |
  | 0x06 | 0x44 | 0x11 | 0x62 |
  | 0x07 | 0x01 | 0x12 | 0x01 |
  | 0x08 | 0x80 | 0x13, 0x14 | 0x00 |
  | 0x09 | 0x00 | 0x15 | 0x62 |

  Registers 0x16 to 0x1f read 0x00. With MODE low: 0x0b = 0x20,
  0x0c = 0x40, 0x0d = 0x00.
- The transmit gain register (0x0a) is 0x7f out of reset: gain set over
  the serial port, code 63, the highest. A transmission keyed straight
  after a load at drive 0 gave full output with the Hermes-Lite 2 based
  image, which never wrote a low code. This project's images write 0x40
  (the lowest) at start-up and keep it there except while transmitting
  ([rtl/common/rbv_adseq.sv](../rtl/common/rbv_adseq.sv)).
- The TxPGA spans 7.5 dB on the DAC output and 19.5 dB on the IAMP
  outputs, in 0.5 dB steps. Measured through the PA board: about 1 dB of
  output per gain code over codes 10 to 25.
- The chip has analog and digital loopback (register 0x0d bits 7 and 6);
  the images use digital loopback, with the TxDAC and IAMP powered down,
  for the transmit self-test.

## 6. Clock

| State of the AD9866 | Pin 53 | Pin 71 (RXCLK) | RX sync edges |
|---|---|---|---|
| Held in reset | 38.4005 MHz | 76.801 MHz | none |
| Reset released, registers at their defaults | 38.4007 MHz | 76.801 MHz | 38.4007 MHz |
| Register 0x04 written with 0x36 | 76.8016 MHz | 153.603 MHz | 76.8016 MHz |

- The board's oscillator runs the AD9866 at 38.4 MHz; pins 53 and 69
  carry its CLKOUT1. At reset register 0x04 is 0x01 (PLL x2, ADC from
  OSCIN): DAC clock 76.8 MHz, CLKOUT1 38.4 MHz. 0x36 sets x4, /2 and the
  ADC from the PLL: DAC clock 153.6 MHz, ADC 76.8 Msps, CLKOUT1 76.8 MHz
  ([AD9866 datasheet](https://www.analog.com/media/en/technical-documentation/data-sheets/ad9866.pdf), Table 11). The radio's
  76.8 MHz exists only after that write.
- Frequencies are against the Pi's clock (the sample clock against the
  Pi's: [Test results](../../docs/testing.md)). On one board the radio tunes 22.9 ppm high: FT8 decodes
  read 161 to 163 Hz low on 40 m, 0 to 2 Hz off with the correction
  ([calibration](../../docs/calibration.md)).

## 7. PA header (CN301) and the PA board

| CN301 pin | FPGA pin | Signal | Grade |
|---|---|---|---|
| 3 | 144 | `exttr` / ptt_out | proven that 144 or 143 keys the PA board |
| 4 | 143 | `inttr` | as above |
| 5, 6 | 142, 141 | paddle dash, dot; inputs, weak pull-up | source |
| 7 | 137 | `envbias` (preamp bias) | source |
| 8 | 136 | `envpa` | source |
| 9, 10 | 135, 133 | unused | schematic |
| 13 | 121 | PTT in; input, weak pull-up | source |
| 14 | 120 | key in; input, weak pull-up | source |
| 15, 16 | 119, 115 | FPGA SDA, SCL | schematic |
| 17, 18 | | SDA, SCL from the Pi header | schematic |

Pins 1 and 2 are 5 V and 3.3 V, 19 and 20 ground (schematic). The ten PA
header inputs (FPGA 120, 121, 141, 142, 115, 119, 125, 132, 133, 135) all
read high with the PA board fitted and nothing keyed. With PA enable clear
(`envpa` and `envbias` low) the PA board still transmits when `exttr` or
`inttr` is high. Its bias is set by its two trimmers only, and it has no
I2C device (proven). How this project's images drive these lines:
[interfaces.md](interfaces.md).

## 8. Speeds measured on the wiring

| Path | Measured | Result |
|---|---|---|
| SPI, Pi to FPGA | 12.5 MHz clock | every transfer correct |
| RX bus, Raspberry Pi 5 PIO | GPIO 6 at 20 MHz within a value, 2.37 million values per second | no stream errors |
| TX bus, Raspberry Pi 5 PIO | GPIO 4 at 3.57 MHz, 102 000 words per second | throttled correctly by ready |
| I2S, Raspberry Pi 4 PCM block with DMA | 61.44 MHz bit clock, both directions, 10 minutes | no errors ([linktest-results.md](linktest-results.md)) |
| RX bus, Raspberry Pi 4, CPU-clocked GPIO | up to 768 000 values per second | no stream errors |
| RX bus, Raspberry Pi 4, SMI read strobes on GPIO 6 | 9 million strobes per second | no stream errors; at 10.6 million, resyncs |
| FPGA to AD9866 data | 153.6 MHz | receive and transmit work |

## 9. Not known

- The part numbers printed on the FPGA, the converter, the oscillator and
  the regulators of each board.
- Which of FPGA 144 and 143 switches the PA board's relay, and what the
  PA board does with `envpa` and `envbias`.
- The PA_CUR header beyond its current-sense output.
- What the PA lines do while the FPGA is not configured, from power-on
  until the driver loads the gateware and during every reload. The device
  family releases user pins with weak pull-ups then, and the PA lines key
  on a high level; whether a weak pull-up keys the PA board is not known.
  Check: the PA board on a dummy load, its supply current watched, the Pi
  powered with the driver disabled, the TX LED, the relay and CN301 pins 3
  and 4 noted.
- Whether the boards are identical. One board gave no RF output on
  transmit when tried; the cause was not investigated.
- The board's frequency range, receive and transmit, measured.
