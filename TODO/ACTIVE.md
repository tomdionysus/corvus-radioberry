# Active work

Open work only, ordered by dependency: take the first unchecked item whose
dependencies are done. Each item names its acceptance test. A finished
item is removed from here and recorded at the top of
[TODO/COMPLETED.md](COMPLETED.md) with its date.

## Where things stand

- Released: v0.8.0 (2026-11-30; Raspberry Pi 4 and 5, Linux 6.12 and
  6.18). The radio core is this project's own
  ([gateware/docs/core.md](../gateware/docs/core.md)); the images have
  their own registers and the driver translates clients' Hermes-Lite 2
  commands; one image per board (`rpi5-pio`, `rpi4-i2s`) for each FPGA,
  the driver loading the 10CL025 image and falling back to the 10CL016
  image; the 10CL025 images receive and transmit on hardware, and users report the same for the 10CL016 images (no 10CL016 board here); the optional SoapySDR module;
  DKMS skips kernels older than 6.12, and the install says when no driver
  was built for the running kernel.
- Planned, not started: transmit predistortion in the gateware
  ([2026-11-20-dpd.md](2026-11-20-dpd.md)). Its first stage is a bench
  measurement with the board owner; nothing else starts before it.
- Hardware at hand: no radio Pi of the project's own; the Raspberry Pi 4
  and the Raspberry Pi 5 test machine are gone. The board owner fits the
  board to a build-cluster Raspberry Pi 5 for a check when offered.

## Resume here

- IN PROGRESS: 0.8.1 on `item/release-0.8.1` (owner, 2026-12-14). Its
  feature: when AD9866 register 0x04 is still wrong after the driver's
  restart and reload, the driver retries in the background (a reload
  every 15 s while /dev/radioberry is closed, up to 10 minutes), logging
  how long it took; open() waits meanwhile (radioberryd opens at start
  and exits on failure, so refusing would hit systemd's restart limit).
  Done: the code, its decision logic `rb_ad_retry_next()` unit-tested
  (driver_tests 44 cases pass), docs and CHANGELOG, checkpatch clean,
  W=1 and sparse module build clean. Hardware check done on a cluster
  Pi 5 (2026-12-14, one run each): healthy board 0x36 at once, no retry,
  rbcat clean at 192k and 384k; a test build reading 0xff for the first
  five reads retried and passed "after 50 s (3 reloads)", a waiting rbcat
  opened after 56 s and streamed clean; SIGTERM ends a waiting open in
  13 ms; rmmod between retries 55 ms, no warnings; FT8 decoded on 20 m.
  Full `tools/ci-pi.sh` at 92dd698 on a cluster Pi 5 (no kernel headers
  there, so no sparse or module build; both clean earlier): format, SPDX,
  version, checkpatch, overlay, clang-tidy, release build 406 tests,
  all six Verilator sims, ASan/UBSan 403 tests, coverage 393 tests and
  100% of 5658 lines. PR #3 merged into main (bed689c), tagged v0.8.1,
  pushed to both remotes; develop fast-forwarded to main. Packages
  built from the tag, in the apt incoming folder.
  Next, in order: the owner signs and uploads; check live against local;
  `gh release create v0.8.1` with the debs; CI green on main.
- Open (owner): corecmp's reference revisions (b8b7fc9, bbf2960) are in
  no branch or tag, so `tools/ci-pi.sh` fails corecmp in a fresh clone;
  an archive tag for each (as archive/rpi4-smi) would fix it.
- Open (owner): GitHub wrote PR #3's merge commit with the account's
  gmail address, not the tomcully.com one the history now uses.
- History rewritten (owner, 2026-12-14): every commit and tag now Tom
  Cully with the tomcully.com address, force-pushed to both remotes; old
  history in build/before-author-fix.bundle, id map in
  build/author-fix-commit-map. Old clones must reset onto the new
  history.
- The 10CL016 user's board: after a cold start the AD9866 answered a
  sysfs reload at 147 s, not at 8 s; 384k then ran clean (the earlier
  stutter was this fault). The user runs a wait-and-reload script as a
  `radioberry.service` drop-in (given by email, not in the repository)
  and is collecting cold-start logs. Hypothesis (unverified): the AD9866
  is held in reset or its digital side unpowered, since the FPGA's clock
  (the AD9866's CLKOUT1) runs while its serial port reads 0xff. Public
  reports tie such faults to third-party board builds, one on a 10CL025.
  Open questions for the user (owner sends): seller, colour, layer
  count, rbprobe straight after a faulty cold start, a photo.
- Left: the protoprobe rate-tolerance tests (the feeder catches up).
- Waiting on the owner: the reply to the user asking about a 100 Hz
  offset (drafted).
- Waiting on the board owner: the stage 0 bench session of the
  predistortion plan.

## Standing decisions

- A release only for new functionality or a need, or one patch gathering
  bug fixes for software already in users' hands, never one per bug; no
  tag, bump or staging without the owner's yes (owner, 2026-12-13).
- The 10CL016 user's cold-boot 0xff from AD9866 register 0x04 is that
  board's hardware (owner, 2026-12-13): the AD9866 never returns 0xff
  there in normal operation, it ignored two resets, and no other install
  shows it.
- The driver works around such slow boards itself (owner, 2026-12-14,
  superseding "no software fix" and the 0.8.1 park): a background retry,
  on by default with no setting, because it costs nothing on a healthy
  board (the first read passes and no retry starts) and a setting off by
  default would hide it from the users who need it. In the driver, not
  the daemon: the daemon runs unprivileged and the reload refuses while
  the device is open. This is 0.8.1.
- 0.8.1's gates (owner, 2026-12-14): the cluster Pi 5 hardware check
  stands as the hardware gate (no Pi 4 exists, no install gate); kernels:
  the running 6.12 kernel only, not the 11-kernel matrix, since the
  matrix would take a shared node through 11 reboots; the PR merges after
  full CI passes.
- A release goes up as a pull request (owner, 2026-12-14); feature
  branches still squash into develop as before. 0.8.1 is PR #3.
- One package for both FPGAs (owner, 2026-12-13): the board offers no
  readable FPGA type, so the driver infers it from which image loads.
- Every branch, tag and deletion goes to both remotes, GitHub and the
  forge (owner, 2026-12-13).
- The driver checks AD9866 register 0x04 after every gateware load and
  repairs it (restart, then reload) rather than reloading blindly on
  every cold boot (owner, 2026-12-13): costs nothing on a healthy board
  and its log line confirms or rules out the cause.

- C++20 throughout; C only in the kernel module and the ABI header.
- Unit tests on every component with 100% line coverage, enforced by the
  coverage build; kernel module logic compiled into a userspace test
  binary. Catch2 v3, gcov with lcov reports, ASan and UBSan test builds.
- Testing effort: each test once; a repeat needs a stated reason. ASan,
  TSan and the full CI run for releases, not for every commit.
- Dependencies from Debian trixie packages only: catch2, libyaml-cpp-dev,
  nlohmann-json3-dev, libspdlog-dev, libliquid-dev, libgpiod-dev,
  libi2c-dev, libsystemd-dev.
- Build with CMake throughout, including the kbuild wrapper for the
  module. Users install the Debian packages (the module through DKMS,
  built by [tools/build-deb.sh](../tools/build-deb.sh)); `cmake --install`
  is for development only.
- Gateware: one image per board for each FPGA (10CL025, and 10CL016 with
  `FPGA=CL016 tools/build.sh`), built from `gateware/`
  with Quartus Prime Lite 23.1std.1 in Docker on an x86-64 machine, one
  build at a time; bitfiles are committed and the Pi only installs them.
  The radio core is `gateware/rtl/core/` (`rbv_core.sv` and its blocks,
  each checked against the Hermes-Lite 2 block it replaced); the archive
  in `gateware/source/` supplies the coarse NCO table and the receive
  filter's coefficients and is the simulations' reference. Simulations
  run on a build Pi (`VERILATOR=1 tools/sim.sh`, or `SIM_LOCAL=1` for
  Icarus); `tools/ci-pi.sh` runs six of them. RTL is written for the
  device and Quartus, never bent to a tool's subset. A change is swept
  over three seeds of each image, the release too; a release whose image
  sources are unchanged rebuilds each image once and checks it
  byte-identical to the tested seed. Every Quartus run's data goes to the
  toolchain session (Miach). The radio never appears as a sound card.
- The driver picks its transport from the SoC: Pi 5 PIO with `rpi5-pio`,
  Pi 4 I2S with `rpi4-i2s`. One overlay, `dtoverlay=radioberry`, on both.
- CL016 (board owner, 2026-11-29): six receivers (the receive filter's
  sample memories split by depth, `FIR_MAX_DEPTH 256`), images for both boards;
  the driver loads the 10CL025 image and falls back to the 10CL016 image
  when the FPGA rejects it. The
  CL016 ships with its AD9866 TX timing miss documented (board owner,
  2026-11-08). The project has no 10CL016 board: its results are users'
  reports, and the docs say so (board owner, 2026-12-12).
- The daemon assumes nothing about the image: gateware details (FIFO
  sizes, latencies) belong to the gateware and the driver.
- No transmit test without the board owner's explicit permission for that
  specific test, with the dummy load and amplifier state confirmed. Any
  PTT is a transmission. Transmit code is proved first against fakes and
  in loopback.
- The FPGA registers and the pins between the Pi and the FPGA are internal
  to this project, so they can change between releases; `LLMS.yaml` does
  not list them as interfaces (board owner, 2026-12-11).
- Names: daemon `radioberryd`, unit `radioberry.service`, config
  `/etc/radioberry/config.yaml`, module `radioberry.ko`, C++ namespace
  `radioberry`, tools `rbprobe`, `rbcat`, `rbctl`, `p1probe`, `p2probe`.
- Installed config: `frequency_ppm: 22.9`, `realtime: false`, transmit
  off.
- Config files in YAML via yaml-cpp. Tool output in three forms: human
  text (default), `--json` via nlohmann/json, `--yaml` via yaml-cpp.
- Logging with spdlog: stderr in the foreground, journal as a service.
- Runtime privileges: system user and group `radioberry`, udev rule for
  `/dev/radioberry`, unit grants CAP_SYS_NICE and CAP_IPC_LOCK; never root.
- CI is [tools/ci-pi.sh](../tools/ci-pi.sh) on a Pi (directly or with
  `--remote`), run before a release. GitHub Actions runs its userspace
  half on every push ([.github/workflows/ci.yml](../.github/workflows/ci.yml)),
  uploads coverage to Codecov, and runs CodeQL.
- Workflow: each feature or milestone on its own branch (a part of a
  larger one merges into its parent first), squashed into one commit on
  `develop` when complete; `develop` merged into `main` only at a version
  tag. No pull requests.
- Protocol 2: transmit I/Q at 192 ksps resampled in the daemon with
  liquid-dsp; discovery advertises the gateware's receiver count, one DUC,
  48 to 384 ksps, no wideband, diversity or audio.
- RX capacity: about 2.37 million values per second over the Pi 5's PIO
  bus (six receivers at 192 ksps), 1.536 million over the Pi 4's I2S link
  (four at 192 ksps). The daemon runs fewer receivers than asked for above
  it, never fewer than one.
- Code style: clang-format 19, Google base, 4-space indent, 100 columns;
  `-Wall -Wextra -Wpedantic -Wconversion -Wshadow -Werror`. The kernel
  module and ABI header use kernel style and are not clang-formatted.
- Version string from `tools/version.sh` (the newest release tag in the
  history, as `git describe` writes it), embedded at configure time and
  used by the package build; plain `git describe` named an older release
  on `main` after merges (a source build of 0.8.0 reported
  `v0.6.1-9-ge25e1e4`). The driver's version string follows the release.
- Installed `frequency_ppm: 22.9` stays the default (board owner,
  2026-12-12); it is one board's figure, so the docs say every board must
  be calibrated.
- CI must pass reliably (owner, 2026-12-13): a flaky failure is a bug,
  found by reading and fixed, never retried.
- Tests run once. A race or timing fault is found by reading the code and
  shown by a test that forces it (fails without the fix, passes with it);
  where it cannot be forced, the missing seam is the work. Rerunning a
  suite many times to catch a failure is not accepted (board owner,
  2026-12-11).

## 2. Gateware (`gateware/`, `driver/`)

- [ ] [Gateware review](../gateware/docs/review.md) findings still open:
      1.3 to 1.7, 2.3 to 2.5, 3.4 to 3.7, 4.3 to 4.5, 5, 6, 7.2, 7.3,
      7.5, 8, 9.3 to 9.5, 10.2, 10.4. Taken as they come up; none is
      being worked on.
- [ ] Measurements left from the takeover, on the board: the receive
      noise floor at each rate with the input on the dummy load and the
      LNA at its lowest, against stage 1's image (the CIC pruning's
      tolerance, estimated +0.2 dB at 48 ksps); the transmit spectrum
      (dither on) where a receiver can measure it safely; the receive
      response per rate against the computed one (review 5, 6, 8).
      Acceptance: the figures recorded beside the computed ones.
- [ ] The ADC input's data window measured on the board: since 0.7.0 the
      capture clock is about 102 ps later than the core's, which centres
      it in the window the inherited constraint gives (+0.109 setup,
      +0.174 hold at the worst corners). A larger margin needs the
      AD9866's real output timing on this board's clock path. Acceptance:
      the constraint checked against a measured window.
- [ ] TX bit 4 (FPGA pin 105): its output buffer (5.43 ns slow, 3.16 ns
      fast at 2 mA, the only drive 3.3-V LVCMOS offers) misses the
      AD9866's window under the strict constraint, and no launch phase
      fits; relaxed in the constraints and kept by the board owner's
      decision. `tools/worst.sh` prints its strict setup and every TX
      pin's hold under the datasheet's 1.5 ns. Investigate only if bits 4
      or 10 of transmitted samples show errors.
- [ ] The board's frequency range, measured: receive response from a
      signal source swept down from 30 MHz until it falls away, and the
      transmit side into the dummy load (keyed: the board owner's
      go-ahead per run). Acceptance: the limits in the hardware docs.
- [ ] Receive level of the radio's own transmission: keyed into the
      dummy load at 12 W, the receiver tuned to the tone saw -22.7 to
      -22.9 dBFS on the Pi 5 with 0.7.0's images and -48.6 with stage 7's
      on the same board, and -33 to -61 dBFS on the Pi 4 across images.
      The path (leakage on the board) is not known. Matters for the
      predistortion plan. Acceptance: explained by a measurement.
- [ ] Pi 4 transmit, image TX underruns: 482 on 30 m (0.5.0 era), 2062
      in bursts with 0.6.0 (4 of 5 within 2 s of an under-voltage), 827
      in one session of 2026-11-19 that also had a daemon restart and a
      sample-rate change mid-session, and 0 in three later contacts.
      Acceptance: the cause found from a counter log, or none in a month
      of use without restarts.
- [ ] Transmit drive curve: power rose about 1.06 dB per AD9866 gain code
      against the datasheet's 0.5 dB. Cause unknown (PA gain with level,
      TxDAC/IAMP split, the board's register 0x0e). Measurement first.
- [ ] Receiver-count stress run on hardware now that the driver holds no
      RX clock (review finding 2.3).
- [ ] Six receivers starting at once on the Pi 5: the first RX period has
      2 resyncs and 4 dropped words (driver debug log), from
      `radioberryd` (`p2probe --receivers 6`) and the SoapySDR module
      alike, not every start. Acceptance: the cause found, or shown to
      be the receiver-count change landing in the first period.
- [ ] Optional: a lock-phase status bit in the I2S image, so each TX
      stream's realign is attributable (explanation now inferred).
- [ ] Optional: this project's own filter coefficients. The receive and
      transmit filters use the Hermes-Lite 2 project's (by James
      Ahlstrom N2ADR and Phil Harman VK6APH). Design filters to the same
      or a tighter specification with a tool of this project's, in C++.
      Acceptance: the response measured against the original's; the
      board owner decides.

## 3. Kernel driver remainder (`driver/`)

- [ ] Upstream review: the driver has not been through review on the
      kernel mailing lists.
- [ ] Bookworm, if it is to be supported: the four source changes and the
      packaging findings in [test-matrix.md](../docs/test-matrix.md)
      (service not enabled, DKMS skipping the Pi 5's newer kernel at
      install, libgpiod from backports at run time), a `bookworm` suite in
      the repository, and the kernel matrix there. The board owner
      decides.

## 4. Daemon (`daemon/`)

- [ ] HL2 drive compatibility: the HL2 gateware takes 0x09's top four
      bits as AD9866 TX gain codes 0 to 15, the RadioBerry images map the
      whole byte to codes 0 to 39, and the PA hat is not the HL2's, so HL2
      software sends far too little drive. With the measured curve
      (section 2), decide whether `radioberryd` maps HL2 drive to
      RadioBerry codes. Current piHPSDR (dl1ycf 900b1c94,
      `radio_calc_drive_level`) sends the 0x09 byte as a 0.5 dB attenuator
      step and the rest in the TX I/Q amplitude.
- [ ] Integration test: fault injection for every fail-safe path in the
      daemon tests that run `p1probe` and `p2probe` against it
      ([tools/protoprobe/tests/daemon_test.cpp](../tools/protoprobe/tests/daemon_test.cpp)).
- [ ] piHPSDR at 384 ksps on the Pi 4 stalled and exited; the kernel
      counted UDP receive-buffer drops (none on send), so the client fell
      behind. Confirm with per-socket drops (`ss -uamp`) while it runs;
      a larger `net.core.rmem_default` is the board owner's decision.

## 6. SoapySDR module (`soapy/`)

- [ ] Quisk keyed on the Pi 4 (USB, no audio in): the image counted 180
      TX underruns in about 8 s keyed; the burst from a program that
      writes continuously counted none. Acceptance: the same count on the
      Pi 5, and what Quisk writes while keyed.
- [ ] `rbsoapytest` ([hardware tests](../soapy/docs/hardware-tests.md)) on
      the Raspberry Pi 5: not run there.
- [ ] The driver's TX underrun count rose by 5 across each loopback burst
      on the Pi 4, none of them while the burst was written; the image
      took every sample and counted no underrun. Acceptance: where the 5
      are counted, from the driver.
- [ ] Quisk on the Pi 4: three "RX samples dropped" warnings as it
      started, none in the 30 s after. Acceptance: the same start on the
      Pi 5 compared.
- [ ] Programs written for the SoapyRadioberry module:
      [SOAPYSDR-COMPAT.md](SOAPYSDR-COMPAT.md) lists where the interfaces
      differ and what could be matched. The board owner decides, after
      asking which calls such programs make.

## 7. Tests

- [ ] One SoapySDR module test failed once (1 of 45 cases, 1 assertion)
      in a run on a build Pi under another session's -j4 load,
      2026-11-20; which case was not captured. Acceptance: the
      timing-dependent case found by reading the tests (waits on wall-clock
      time rather than on an event), and a test that forces the failing
      order, failing before the fix and passing after it.

## 8. Hardware validation

Transmit items each need the board owner's go-ahead at the time.

- [ ] Two-tone linearity, measured properly: piHPSDR's own two-tone
      generator into the dummy load at three drives, products read on a
      separate receiver, with and without the amplifier after the PA
      board. An old run with a test client gave -13 to -15 dBc at every
      drive from 64 to 170, which a real amplifier does not do (the test
      signal is suspected). This is stage 0 of the predistortion plan.
- [ ] Keyed with no RF out for about a minute on the Pi 4 (2026-11-19,
      once; the daemon logged whole transmissions). The board owner's
      view: WSJT-X, or RF from a nearby kilowatt station. Acceptance: the
      cause found, or a repeat caught with the TX audio level, the image
      counters and receive stalls logged together.
- [ ] SparkSDR and Quisk receive and tune via Protocol 1.
