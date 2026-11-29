#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Compiles a gateware project with Quartus Prime Lite in the Docker image
# radioberry-quartus:23.1std.1 (tools/quartus-image.sh), copies the reports
# to build/<project>[-cl016]/ and, for a radio image, the bitfile to
# images/<project>/<FPGA>/radioberry-<project>[-cl016].rbf.
#
#   tools/build.sh rpi5-pio            the Raspberry Pi 5 image
#   tools/build.sh rpi4-i2s            the Raspberry Pi 4 image
#   tools/build.sh linktest            the link test image (build/ only)
#   FPGA=CL016 tools/build.sh rpi5-pio the 10CL016 variant (6 receivers,
#                                      the receive filter's memories split by
#                                      depth; NR=4 FIR_MAX_DEPTH=0 for four)
#   SEED=4 tools/build.sh rpi5-pio     another fitter seed
#   CPUS=4 tools/build.sh rpi5-pio     the container limited to 4 CPUs
set -eu
top=$(cd "$(dirname "$0")/.." && pwd)
image=radioberry-quartus:23.1std.1
project=${1:-}
fpga=${FPGA:-CL025}
[ -n "$project" ] && [ -f "$top/projects/$project/$project.qsf" ] ||
    { sed -n '4,16p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
case "$fpga" in
    CL025) name=$project ;;
    CL016) name=$project-cl016 ;;
    *) echo "FPGA must be CL025 or CL016" >&2; exit 2 ;;
esac
docker image inspect "$image" >/dev/null 2>&1 ||
    { echo "Docker image $image not found: build it with tools/quartus-image.sh" >&2; exit 1; }

out="$top/build/$name"
# Quartus rewrites project files and fills the project directory, so it
# works on a copy with the same depth below the top (the project refers
# to ../../rtl).
work="$top/build/work-$name"
# Emptied in place, not removed: Docker Desktop's file sharing can keep a
# removed directory's old handle, and the next container then starts in
# a directory that no longer exists.
mkdir -p "$out" "$work"
find "$work" -mindepth 1 -delete
cp "$top/projects/$project/$project.qsf" "$top/projects/$project/$project.sdc" "$work/"
# The 10CL016 variant: the same pins and constraints on the smaller device
# (the two share the E144 pinout). Its 56 memory blocks hold six receivers
# when the receive filter's 768-word sample memories take three blocks
# each, split by depth, rather than four split by width.
if [ "$fpga" = CL016 ]; then
    sed 's/^set_global_assignment -name DEVICE 10CL025YE144C8G$/set_global_assignment -name DEVICE 10CL016YE144C8G/' \
        "$top/projects/$project/$project.qsf" >"$work/$project.qsf"
    grep -q '^set_global_assignment -name DEVICE 10CL016YE144C8G$' "$work/$project.qsf" ||
        { echo "$project.qsf: no 10CL025YE144C8G device line to replace" >&2; exit 1; }
    printf 'set_parameter -name NR %s\nset_parameter -name FPGA 1\nset_parameter -name FIR_MAX_DEPTH %s\n' \
        "${NR:-6}" "${FIR_MAX_DEPTH:-256}" >>"$work/$project.qsf"
fi
if [ -n "${SEED:-}" ]; then
    echo "set_global_assignment -name SEED $SEED" >>"$work/$project.qsf"
fi
# The Hermes-Lite 2 archive: the NCO tables and the filter coefficients the
# core reads (no module of it is compiled).
mkdir -p "$work/hl2"
tar -xJf "$top"/source/Hermes-Lite2-*-radioberry-pio.tar.xz -C "$work/hl2"
patch -s -p1 -d "$work/hl2" <"$top/source/hl2-conformance.patch"
echo "compiling $project for the $fpga (a few minutes)"
if ! docker run --rm --platform linux/amd64 ${CPUS:+--cpus "$CPUS"} --user "$(id -u):$(id -g)" -e HOME=/tmp \
    -v "$top:/src" -w "/src/build/work-$name" "$image" \
    quartus_sh --flow compile "$project" >"$out/compile.log" 2>&1; then
    tail -40 "$out/compile.log" >&2
    exit 1
fi
cp "$work/build/$project.rbf" "$out/$project.rbf"
for r in fit.summary sta.summary pin map.rpt sta.rpt fit.rpt; do
    cp "$work/build/$project.$r" "$out/$project.$r"
done
echo "reports in $out (timing: $project.sta.summary; tools/worst.sh $name)"

case "$project" in
    rpi4-i2s | rpi5-pio)
        dest="$top/images/$project/$fpga/radioberry-$name.rbf"
        mkdir -p "$(dirname "$dest")"
        cp "$out/$project.rbf" "$dest"
        if command -v sha256sum >/dev/null 2>&1; then
            hash=$(sha256sum "$dest" | cut -d' ' -f1)
        else
            hash=$(shasum -a 256 "$dest" | cut -d' ' -f1)
        fi
        echo "image ${dest#"$top"/}: $(wc -c <"$dest" | tr -d ' ') bytes, sha256 $hash"
        ;;
esac
