# Building from source

Most people install the packages ([Quickstart](quickstart.md)). To build
and install from source instead, on a Raspberry Pi 4 or 5 running
Raspberry Pi OS (Debian 13 trixie, 64-bit), from the repository root:

```
sudo apt install build-essential cmake pkg-config device-tree-compiler \
    linux-headers-$(uname -r) libliquid-dev libgpiod-dev libi2c-dev \
    libyaml-cpp-dev nlohmann-json3-dev libspdlog-dev libsystemd-dev catch2

cmake -S . -B build
cmake --build build -j
ctest --test-dir build
sudo cmake --install build
```

Then enable the driver, configure and start the service as in the
[Quickstart](quickstart.md), steps 2 to 5.

To build the Debian packages instead, see [Debian packages](packaging.md).
The gateware images come prebuilt; building them needs an x86-64 machine
([gateware/README.md](https://github.com/tomdionysus/corvus-radioberry/blob/main/gateware/README.md)).
Each component's README describes building it on its own:
[driver](https://github.com/tomdionysus/corvus-radioberry/blob/main/driver/README.md),
[daemon](https://github.com/tomdionysus/corvus-radioberry/blob/main/daemon/README.md).

## Build options

| Option | Effect |
|---|---|
| `-DKERNEL_RELEASE=` | build the module for another kernel (default: the running one, if its headers are installed) |
| `-DRADIOBERRY_BUILD_MODULE=OFF` | skip the module |
| `-DRADIOBERRY_ABI_INCLUDE_DIR=/usr/local/include` | build the tools and daemon against the installed ABI header; configuration fails if its ABI version differs from the source tree's |
| `-DRADIOBERRY_BUILD_TESTS=OFF` | skip the unit tests (and the need for Catch2) |
| `-DRADIOBERRY_BUILD_EXAMPLES=ON` | build `ft8rx` and `wsprrx` |
| `-DRADIOBERRY_BUILD_SOAPY=ON` | build the [SoapySDR module](soapy.md); needs `libsoapysdr-dev` |

## What `cmake --install` places

| What | Where |
|---|---|
| kernel module | `/lib/modules/$(uname -r)/updates/radioberry.ko` (then `depmod`) |
| overlay | `/boot/firmware/overlays/radioberry.dtbo` |
| gateware images | `/lib/firmware/radioberry-rpi5-pio.rbf`, `radioberry-rpi4-i2s.rbf` and their `-cl016` twins, and `/usr/local/share/radioberry/gateware/<image>/CL025/` and `CL016/` |
| ABI header | `/usr/local/include/radioberry_ioctl.h` |
| `rbprobe`, `rbcat`, `rbctl`, `p1probe`, `p2probe` | `/usr/local/bin/` |
| `radioberryd` | `/usr/local/sbin/` |
| `radioberry.service`, sysusers.d entry, udev rule | `/usr/local/lib/systemd/system/`, `/usr/local/lib/sysusers.d/`, `/usr/local/lib/udev/rules.d/` |
| `i2c-dev` loaded at boot | `/usr/local/lib/modules-load.d/radioberry.conf` |
| daemon config, if there is none | `/etc/radioberry/config.yaml` |
| SoapySDR module, with `RADIOBERRY_BUILD_SOAPY=ON` | `/usr/local/lib/<arch>/SoapySDR/modules0.8/libradioberrySupport.so` |

After a kernel update, build and install again; the packages do this
automatically.
