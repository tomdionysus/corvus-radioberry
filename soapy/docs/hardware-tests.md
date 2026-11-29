# SoapySDR hardware tests

`rbsoapytest` ([tests/hw/](../tests/hw/)) tests the module through SoapySDR
on a Raspberry Pi 4 or 5 with the RadioBerry attached. It is a SoapySDR
client: it uses the module SoapySDR finds, the installed package's or a
build tree's through `SOAPY_SDR_PLUGIN_PATH`. The unit tests
([tests/](../tests/)) cover the module's logic against a fake device.

## Running it

Built with the unit tests when `RADIOBERRY_BUILD_SOAPY` is on; not part of
`ctest` and not installed. Stop anything that holds `/dev/radioberry`
first:

```
sudo systemctl stop radioberry
sudo build/soapy/rbsoapytest
sudo build/soapy/rbsoapytest "[loopback]"
sudo systemctl start radioberry
```

Catch2's options apply. `RADIOBERRY_SOAPY_ARGS` replaces the device
arguments (`driver=radioberry`); `RADIOBERRY_SOAPY_SECONDS` sets how long
each rate and the idle check run (5). Each test writes its own config
file; `/etc/radioberry/config.yaml` is not read. sysfs is read from
`/sys/bus/spi/devices/spi0.0/`.

## Tests that never key

Run by default, with `allow_tx: false`.

| Test | Checks |
|---|---|
| SoapySDR finds the radio and it identifies itself | one device for `driver=radioberry`; the hardware information and channel counts match sysfs |
| every rate holds at the most channels the link carries | at 48, 96, 192 and 384 ksps, on as many channels as the module activates: the rate within 1%, no overflow, timeout or error, no driver overrun or resync, samples on every channel; no stall |
| an open device with no stream costs nothing | the module's threads make no context switch and use no CPU, and the image sends nothing to the Pi |
| transmit is refused when the config does not allow it | `DRIVE` stays 0; TX activation gives `SOAPY_SDR_NOT_SUPPORTED`; every write fails; the image's keying register stays 0 and it takes no TX sample |

## Loopback tests

Hidden; run with `"[loopback]"`, as root. They key the radio in the
AD9866's digital loopback (sysfs `tx_loopback`), in which the image holds
the PA lines low, with `allow_pa: false` and `DRIVE` 0, and they do not
key unless the image's control register shows loopback on and the PA not
allowed. `tx_loopback` is 0 again after each. They are transmit tests
under the safety rules in [CONTRIBUTING.md](../../CONTRIBUTING.md).

| Test | Checks |
|---|---|
| a burst in loopback comes back as its tone and unkeys | two seconds of a tone 1 kHz above 14.120 MHz: keyed while written; received above -30 dBFS with the image 90 dB below it; the image took every sample, with no sequence gap, bad frame, overflow or underrun; no driver underrun while the burst is written; unkeyed within 0.5 s of the last write |
| a program killed while keyed leaves the radio unkeyed | a child process keys and writes; killed with `SIGKILL`, the keying register is 0 within a second |

## Results

Raspberry Pi OS trixie, the module from the packages, `radioberryd`
stopped. Pi 5: kernel 6.12.75. Pi 4: 6.18.60.

| Check | Pi 5 | Pi 4 |
|---|---|---|
| `SoapySDRUtil` | | `--find` lists the radio with the service running; `--make` gives the busy message; `--probe` with it stopped |
| Rates, 60 s each | held, no overflow: six channels at 48, 96, 192 ksps, three at 384 ksps; `SoapySDRUtil` about 2% of a core | held, no overflow: six channels at 48 and 96 ksps, four at 192, two at 384; `SoapySDRUtil` 4 to 5% of a core |
| FT8 from a capture, `jt9` | six channels on six bands at once, 20 m 45 decodes a period; 0 overflows | six bands at once at 48 ksps (20 m 20 and 11 decodes, 40 m 13 and 9, 30 m, 17 m and 15 m fewer, 80 m none), four at 192 ksps; 0 overflows |
| Clients receiving | GNU Radio (45 decodes), Quisk 4.2.32, CubicSDR 0.2.7 | GNU Radio 3.10.12 (21 decodes), Quisk 4.2.32, CubicSDR 0.2.7 |
| Idle, device open | 0 context switches, 0 CPU ticks in 30 s | 0 context switches, 0 CPU ticks, no I2S or DMA interrupt in 30 s |
| `allow_tx: false` | TX refused; no command with run, permission, PA or PTT | TX activation `SOAPY_SDR_NOT_SUPPORTED`, writes fail, keying 0, no TX sample taken |
| Loopback burst | tone -20.4 dBFS, image below -146 dBFS, 0 image TX underruns, unkeyed when the last sample was taken | tone -21.2 dBFS, image -154 dBFS, the image took every sample, 0 image TX overflows and underruns, unkeyed 0.11 s after the last write |
| Program killed while keyed | keying, control, status2 0 | keying 0 |
| `rbsoapytest` | | 4 tests and the 2 loopback tests pass |
| Dummy load, `DRIVE` 5 dB | PTT and PA on and off cleanly | external PA in line: PTT and PA on and off cleanly, drive 67, unkeyed 0.11 s after the last write, 0 image TX overflows and underruns |
| Quisk keyed, PA HAT, external PA | external amplifier and tuner in line: 1.9 W at the tuner | dummy load, `DRIVE` 5 dB: keyed and unkeyed through rigctl, keying 0 after |
| Existing stack | `rbdrivertest` 12/12; `ft8rx` 0 lost over Protocol 1 and 2 | `rbdrivertest` 12/12; `ft8rx` 0 lost over Protocol 1 (23 decodes) and 2 (30) |

The loopback tone levels in the table are 6 dB low (the window's gain was
not removed); `rbsoapytest` reports -14.4 dBFS for the same burst on the
Pi 4.
