#!/bin/bash

# Save Arch Linux ARM's kernel and the firmware the installer uses, as they are today, as a small
# pacman repo [swarmarchy-kernel]. Arch Linux ARM keeps no old package versions, so this is what
# lets an ISO be rebuilt later from an older package set with that set's kernel
# (the "from" input of the private ISO workflow). Installed machines never use it; they
# keep updating their kernel from Arch Linux ARM.
#
# Runs as root inside an Arch Linux ARM container (menci/archlinuxarm), as
# the private ISO workflow (iso/github-workflows/build-iso.yml) does:
#   packages/snapshot-kernel.sh <output dir>

set -euo pipefail

out=$1
# The kernel (modules and the board device trees ship in it) and the firmware the installer
# puts on Snapdragon X laptops: Wi-Fi and Bluetooth, the speaker amplifiers, the Qualcomm
# GPU/DSP files, and the licence files the others depend on.
packages=(linux-aarch64 linux-firmware-atheros linux-firmware-cirrus linux-firmware-qcom linux-firmware-whence)

# pacman's download sandbox needs Landlock, which some kernels lack.
grep -q '^DisableSandbox' /etc/pacman.conf ||
  sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
pacman-key --init
pacman-key --populate archlinuxarm
pacman -Sy

mkdir -p "$out"
# -dd: these packages only, not their dependencies.
pacman -Swdd --noconfirm --cachedir "$out" "${packages[@]}"

cd "$out"
shopt -s nullglob
pkgs=(./*.pkg.tar.xz ./*.pkg.tar.zst)
shopt -u nullglob
(( ${#pkgs[@]} == ${#packages[@]} )) || { echo "expected ${#packages[@]} packages, got ${#pkgs[@]}" >&2; exit 1; }
repo-add swarmarchy-kernel.db.tar.gz "${pkgs[@]}"
# A release asset cannot be a symlink.
for link in swarmarchy-kernel.db swarmarchy-kernel.files; do
  cp --remove-destination "$(readlink "$link")" "$link"
done

# The kernel is GPL-2.0: say exactly which build this is and where its source is.
kver=$(pacman -Si linux-aarch64 | awk -F' *: ' '/^Version/ {print $2; exit}')
cat >KERNEL-SOURCE.txt <<EOF
linux-aarch64 ${kver}, downloaded from Arch Linux ARM on $(date -u +%Y-%m-%d).
Build recipe (PKGBUILD, patches, kernel config): https://github.com/archlinuxarm/PKGBUILDs/tree/master/core/linux-aarch64
Upstream source: https://www.kernel.org/pub/linux/kernel/ (the version above, before the "-" release suffix)
The firmware packages are redistributed under the licences in linux-firmware-whence.
EOF
ls -l
