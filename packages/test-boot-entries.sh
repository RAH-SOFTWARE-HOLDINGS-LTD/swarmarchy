#!/bin/bash

# Check that a set of packages still writes Limine boot entries a Snapdragon X laptop can boot.
# limine-mkinitcpio-hook 1.41.0 began writing UKI entries on aarch64, which Limine cannot hand a
# device tree to, and Snapdragon installs stopped booting (2026-12-12). This sets up Limine the
# way install/login/limine-snapper.sh does on a board that needs a device tree, installs the
# given packages' Limine tools, and fails unless /boot/limine.conf has a linux-protocol entry
# under global_dtb whose kernel and initramfs exist.
#
# Runs as root inside a PRIVILEGED Arch Linux ARM container (it loop-mounts a FAT image at /boot):
#   packages/test-boot-entries.sh <swarmarchy checkout> <package dir>
# <package dir> holds the candidate limine-mkinitcpio-hook (and limine-snapper-sync) packages.

set -euo pipefail

repo=$1
candidates=$2
dtb="dtbs/qcom/x1e80100-lenovo-yoga-slim7x.dtb"

fail() { echo "BOOT ENTRY TEST FAILED: $*" >&2; [[ -f /boot/limine.conf ]] && cat /boot/limine.conf >&2; exit 1; }

grep -q '^DisableSandbox' /etc/pacman.conf ||
  sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
pacman-key --init
pacman-key --populate archlinuxarm
pacman -Sy

# A FAT32 boot partition at /boot, as the installer makes (Limine's tools insist on FAT).
pacman -S --noconfirm --needed dosfstools
truncate -s 512M /tmp/esp.img
mkfs.vfat -F 32 /tmp/esp.img >/dev/null
mkdir -p /boot
mount -o loop /tmp/esp.img /boot

pacman -S --noconfirm --needed linux-aarch64 limine mkinitcpio
[[ -f /boot/$dtb ]] || fail "the kernel package no longer installs /boot/$dtb"

# What limine-snapper.sh writes before installing limine-mkinitcpio-hook, on a device-tree board.
cp "$repo/default/limine/default.conf" /etc/default/limine
sed -i 's|@@CMDLINE@@|root=UUID=00000000-0000-0000-0000-000000000000 rw|' /etc/default/limine
sed -i 's/^ENABLE_UKI=.*/ENABLE_UKI=no/' /etc/default/limine
printf '%s\n' 'EFI_REGISTER=no' 'ENABLE_LIMINE_FALLBACK=no' >>/etc/default/limine
cp "$repo/default/limine/limine.conf" /boot/limine.conf
sed -i "1i global_dtb: boot():/${dtb}" /boot/limine.conf
install -Dm755 "$repo/bin/swarmarchy-hook-kernel-vmlinuz" /usr/lib/swarmarchy/bin/swarmarchy-hook-kernel-vmlinuz
install -Dm644 "$repo/system/etc/pacman.d/hooks/85-swarmarchy-kernel-vmlinuz.hook" /etc/pacman.d/hooks/85-swarmarchy-kernel-vmlinuz.hook
/usr/lib/swarmarchy/bin/swarmarchy-hook-kernel-vmlinuz

tools=()
for file in "$candidates"/limine-mkinitcpio-hook-*.pkg.tar.* "$candidates"/limine-snapper-sync-*.pkg.tar.*; do
  [[ -f $file && $file != *.sig ]] && tools+=("$file")
done
(( ${#tools[@]} > 0 )) || fail "no limine-mkinitcpio-hook package in $candidates"
pacman -U --noconfirm --needed "${tools[@]}"

# Installing the hook package generates the entries; run it again in case its hooks did not.
grep -q '^/' /boot/limine.conf || limine-update || true

grep -q '^global_dtb:' /boot/limine.conf || fail "global_dtb is gone from limine.conf"
grep -qE '^[[:space:]]*protocol:[[:space:]]*linux[[:space:]]*$' /boot/limine.conf ||
  fail "no linux-protocol entry (UKI entries cannot be given a device tree)"
for key in path module_path; do
  file=$(grep -m1 -E "^[[:space:]]*${key}:[[:space:]]*boot\(\):/" /boot/limine.conf | sed -E "s|.*boot\(\):/||; s|#.*||") ||
    fail "the linux entry has no $key"
  [[ -f /boot/$file ]] || fail "$key points at /boot/$file, which does not exist"
done

echo "Boot entry test passed:"
sed -n '/^global_dtb/p; /^\/+/,$p' /boot/limine.conf
umount /boot
