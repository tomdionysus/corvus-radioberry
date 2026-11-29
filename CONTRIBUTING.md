# Contributing

Read this, [README.md](README.md), [TODO/ACTIVE.md](TODO/ACTIVE.md) (open
work and standing decisions), [docs/design.md](docs/design.md) and the
README of the component you are changing
([driver](driver/README.md), [daemon](daemon/README.md),
[gateware](gateware/README.md)) before starting. Do not reopen a
standing decision in [TODO/ACTIVE.md](TODO/ACTIVE.md) without saying so.

## Repository layout

```
docs/      user documentation: quickstart, reference, design overview, test results
debian/    Debian packaging (built by tools/build-deb.sh)
driver/    kernel module, device tree overlay, ABI header, logic tests, docs/
daemon/    radioberryd: device layer, session, transmit policy, Protocols 1 and 2, systemd files, docs/
gateware/  FPGA images, their RTL, the Hermes-Lite 2 source archive, build tools, docs/
examples/  ft8rx and wsprrx, example FT8 and WSPR clients (optional build)
tools/     rbprobe, rbcat, rbctl, p1probe, p2probe, shared library, driver tests, CI and check scripts
TODO/      ACTIVE.md (open work), COMPLETED.md (done work), and the plans and notes open items link to
```

## Branches and CI

- Work happens on `develop`, one branch per TODO item
  (`item/<section>-<short-slug>`), squash-merged into it. `main` receives
  `develop` only at version tags, as a merge commit
  (`git merge --no-ff develop`): Codecov files each commit under the first
  branch it was pushed on, so a fast-forward leaves `main` without
  coverage data.
- Packages: `tools/build-deb.sh` on the Pi
  ([docs/packaging.md](docs/packaging.md)). Release packages are built
  from the tagged commit, so their version has no `+git` suffix.
- Build and test on the Pi, not on the workstation. The Pi's address and
  access details are kept outside this repository. Besides the README's
  packages, development needs `sudo apt install clang-format-19 lcov rsync`
  (format check, coverage report, `ci-pi.sh --remote`).
- [tools/ci-pi.sh](tools/ci-pi.sh) is the merge gate. On the Pi it runs
  the format check ([tools/check-format.sh](tools/check-format.sh),
  clang-format 19), the SPDX check
  ([tools/check-spdx.sh](tools/check-spdx.sh)), the kernel's `checkpatch.pl`
  over the driver (no errors or warnings; set `CHECKPATCH` if it is not in
  the kernel build tree's `scripts/`), `sparse` over the driver through
  kbuild (no output), the release, sanitizer
  and coverage builds with their tests, the driver hardware tests (skipped
  while another program holds `/dev/radioberry`), and the coverage
  summary; when the ABI header is installed it also builds the tools
  against it and checks that no userspace compile sees `driver/include`.
  From a workstation, `tools/ci-pi.sh --remote [user@]host` copies the
  working tree to the Pi and runs it there (it needs the main checkout,
  not a git worktree).
- GitHub Actions runs `tools/ci-pi.sh --local` in a Debian trixie
  container on every push to `main` and `develop` (no kernel module and no
  hardware there), uploads the coverage report to Codecov, and runs CodeQL.
  The Pi run stays the merge gate.
- `tools/check-format.sh --fix` applies clang-format 19, which the
  workstation may not have; run it on the Pi and copy the result back.
- [CMakePresets.json](CMakePresets.json) has `default`, `asan`
  (AddressSanitizer and UndefinedBehaviorSanitizer) and `coverage`
  presets; `cmake --build --preset coverage --target coverage` writes an
  lcov report to `build-coverage/coverage/html`.

## Finishing a piece of work

1. The item's acceptance test in [TODO/ACTIVE.md](TODO/ACTIVE.md) passes
   on the Pi.
2. [tools/ci-pi.sh](tools/ci-pi.sh) passes.
3. Tick the item, move its text to the top of
   [TODO/COMPLETED.md](TODO/COMPLETED.md), and update the docs it affects.
4. Squash-merge into `develop` and delete the item branch.

## Code

- C++20 for everything except the kernel module and the ioctl ABI header,
  which are C. GNU extensions off. Warnings are errors.
- Every source file starts with `// SPDX-License-Identifier: GPL-2.0-or-later`
  (`/* ... */` in C and headers shared with the kernel). Code taken from
  a third-party work keeps its copyright and licence header beneath it.
- [.clang-format](.clang-format) is authoritative for C++. The kernel module
  and the ABI header follow kernel style, checked by `checkpatch.pl`.
  Under `--strict` it also asks for `BIT()` and kernel types, which the
  headers shared with userspace cannot use: `BIT()` is an `unsigned long`,
  and the ABI header is userspace API.
- Dependencies come only from Debian trixie packages. Adding one means
  adding it to the README's `apt install` line and
  [docs/licensing.md](docs/licensing.md).
- Every component has Catch2 tests aiming at complete coverage. Logic that
  touches hardware, files or sockets sits behind an interface so tests use
  fakes and fixtures. New code without tests is not finished.
- No emoji anywhere. No AI or tool attribution in code, comments or
  commit messages; the README's AI section is the one statement of it.

## Gateware

- Never edit the Hermes-Lite 2 source archive in `gateware/source/`;
  changes go in `gateware/rtl/`.
- [gateware/README.md](gateware/README.md) has the build: Quartus Prime
  Lite in Docker on an x86-64 machine. Installing Quartus requires the
  person running it to accept the Quartus licence agreement, so ask
  before doing it.
- A changed image passes its simulation and shows positive setup and hold
  slack on every clock before it is committed, together with its row in
  [gateware/docs/provenance.md](gateware/docs/provenance.md). `rbprobe`
  takes the image hashes from the files at configure time.

## Commits

- One logical change per squash commit on `develop`. Subject in the
  imperative, under 72 characters; a body explaining why when it is not
  obvious. No trailers.
- Never commit build output, `.rbf` files outside `gateware/`, or
  anything from the Pi's filesystem.

## Documentation

- Docs state the current facts: what exists, how to install and use it,
  what was measured. No history, no plans (those belong in `TODO/`).
- No dates (except in
  [driver/docs/kernel-debug.md](driver/docs/kernel-debug.md), a dated test
  record), personal names, callsigns, machine paths, addresses,
  hostnames, serials or other identifiers of the development hardware or
  its network. Describe hosts generically.
- [README.md](README.md) holds only the overview, status, installation,
  build options, roadmap, the AI statement and the licence. User
  documentation goes in `docs/`; a component's development documents go
  in its own `docs/`.
- Name other files in the repository with relative Markdown links.
- [TODO/ACTIVE.md](TODO/ACTIVE.md) is the single list of open work; add
  items with an acceptance test. [TODO/COMPLETED.md](TODO/COMPLETED.md) is
  append-only at the top.

## Safety

- No transmit test on the development board without the board owner's
  explicit permission for that test, asked at the time. Anything that
  sets a bit of the KEYING register (PTT or the transmit permission), or
  writes samples while either is set, is a transmit test, whatever the
  drive and PA settings. Receive tests, and TX-path tests with both bits
  clear, need no permission.
- The PA stage is never enabled by default and never without a dummy load
  on the first test of any new code path that can key the transmitter.
- Any code that can assert MOX, PA enable or drive must have a timeout or
  watchdog and a test that proves the fail-safe path clears it.
- Reboots and configuration changes on the development Pi are allowed at
  any time; record anything persistent in
  [docs/testing.md](docs/testing.md).
