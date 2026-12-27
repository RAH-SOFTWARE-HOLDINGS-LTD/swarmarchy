if command -v limine &>/dev/null; then
  sudo tee /etc/mkinitcpio.conf.d/swarmarchy_hooks.conf <<EOF >/dev/null
HOOKS=(base udev keyboard autodetect microcode modconf kms keymap consolefont block encrypt filesystems fsck btrfs-overlayfs)
EOF
  # thunderbolt is NOT a loadable module in ALARM's aarch64 kernel (it is built in, or
  # absent). Listing it in MODULES unconditionally makes every single mkinitcpio run end
  # with "ERROR: module not found: 'thunderbolt'" and "the image may not be complete",
  # on the installer and on every later kernel upgrade. Only add it when it really is a
  # module in the target root's module tree (correct both in the chroot and live).
  if compgen -G "/usr/lib/modules/*/kernel/drivers/thunderbolt/thunderbolt.ko*" >/dev/null; then
    sudo tee /etc/mkinitcpio.conf.d/thunderbolt_module.conf <<EOF >/dev/null
MODULES+=(thunderbolt)
EOF
  else
    sudo rm -f /etc/mkinitcpio.conf.d/thunderbolt_module.conf
  fi

  # Detect boot mode
  [[ -d /sys/firmware/efi ]] && EFI=true

  # Find config location
  if [[ -f /boot/EFI/arch-limine/limine.conf ]]; then
    limine_config="/boot/EFI/arch-limine/limine.conf"
  elif [[ -f /boot/EFI/BOOT/limine.conf ]]; then
    limine_config="/boot/EFI/BOOT/limine.conf"
  elif [[ -f /boot/EFI/limine/limine.conf ]]; then
    limine_config="/boot/EFI/limine/limine.conf"
  elif [[ -f /boot/limine/limine.conf ]]; then
    limine_config="/boot/limine/limine.conf"
  elif [[ -f /boot/limine.conf ]]; then
    limine_config="/boot/limine.conf"
  else
    echo "Error: Limine config not found" >&2
    exit 1
  fi

  CMDLINE=$(grep "^[[:space:]]*cmdline:" "$limine_config" | head -1 | sed 's/^[[:space:]]*cmdline:[[:space:]]*//')

  # Every downstream consumer of root= gets it through this one value: it is
  # substituted into /etc/default/limine below, which the UKI bakes in and
  # limine-update reads, and which the ALARM fallback near the end reads back.
  # So an empty $CMDLINE yields unbootable UKIs *and* an unbootable fallback
  # entry, while every "does an entry exist" check still passes and the install
  # reports success. Derive it from the live system rather than carry on empty.
  if [[ $CMDLINE != *root=* ]]; then
    derived_uuid=$(findmnt -no UUID /)
    derived_subvol=$(findmnt -no FSROOT / | sed 's|^/||')
    if [[ -z $derived_uuid ]]; then
      echo "Error: $limine_config has no usable cmdline and / has no readable UUID" >&2
      exit 1
    fi
    CMDLINE="root=UUID=${derived_uuid} rootflags=subvol=${derived_subvol:-@} rw"

    # Board-gated kernel arguments. The derived cmdline above has ONLY root=, so without
    # this a Snapdragon X board boots but with clocks and power domains gated off:
    # USB-C hubs do not enumerate and the display stack misbehaves -- while the install
    # still reports success. swarmarchy-hw-snapdragon is the one list of these, shared with
    # install_dualboot_bootloader() in swarmarchy-iso's .automated_script.sh, which is where
    # they normally come from. It prints nothing (exit 1) on other hardware.
    if board_args=$(swarmarchy-hw-snapdragon cmdline 2>/dev/null); then
      CMDLINE+=" $board_args"
      echo "Warning: re-added Snapdragon X board kernel arguments to the derived cmdline" >&2
    fi

    echo "Warning: no root= in $limine_config; derived it from the live system" >&2
  fi

  # Write /etc/default/limine *before* installing limine-mkinitcpio-hook, whose
  # post-transaction deploy hook runs limine-install and reads this file. Without
  # it, ESP_PATH falls back to bootctl, which in a chroot prints a warning that
  # gets captured as the path and trips a spurious "invalid ESP" error.
  sudo cp $SWARMARCHY_PATH/default/limine/default.conf /etc/default/limine
  sudo sed -i "s|@@CMDLINE@@|$CMDLINE|g" /etc/default/limine

  # Append any drop-in kernel cmdline configs (from hardware fix scripts, etc.)
  for dropin in /etc/limine-entry-tool.d/*.conf; do
    [ -f "$dropin" ] && cat "$dropin" | sudo tee -a /etc/default/limine >/dev/null
  done

  # UKI and EFI fallback are EFI only
  if [[ -z $EFI ]]; then
    sudo sed -i '/^ENABLE_UKI=/d; /^ENABLE_LIMINE_FALLBACK=/d' /etc/default/limine
  fi

  # Remove the original config file if it's not /boot/limine.conf, so the deploy
  # hook doesn't see conflicting configs on the same ESP.
  if [[ $limine_config != "/boot/limine.conf" ]] && [[ -f $limine_config ]]; then
    sudo rm "$limine_config"
  fi

  # We overwrite the whole thing knowing the limine-update will add the entries for us
  sudo cp $SWARMARCHY_PATH/default/limine/limine.conf /boot/limine.conf

  # Snapdragon boards boot via device tree, not ACPI, and Limine hands a device tree only to
  # the linux protocol (limine CONFIG.md: dtb_path/global_dtb). A UKI boots as `protocol: efi`
  # and gets none, so the board cannot start (2026-12-12 install). Until limine-mkinitcpio-hook
  # 1.41 this never mattered on aarch64: the hook wrote no entries there and the fallback near
  # the end wrote a linux-protocol one. 1.41 writes entries on aarch64, so set them up before
  # the hook package is installed below:
  #   - no UKIs, so the generated entries use the linux protocol;
  #   - global_dtb, which every entry without its own dtb_path inherits, snapshots included;
  #   - the kernel at /usr/lib/modules/<version>/vmlinuz, where the hook looks for it and ALARM
  #     does not put it (85-swarmarchy-kernel-vmlinuz.hook keeps it there on kernel updates).
  board_dtb="$(swarmarchy-hw-snapdragon dtb 2>/dev/null || true)"
  if [[ -n $board_dtb ]]; then
    sudo sed -i 's/^ENABLE_UKI=.*/ENABLE_UKI=no/' /etc/default/limine
    grep -q '^global_dtb:' /boot/limine.conf ||
      sudo sed -i "1i global_dtb: boot():/${board_dtb}" /boot/limine.conf
    sudo /usr/lib/swarmarchy/bin/swarmarchy-hook-kernel-vmlinuz
  fi

  # On aarch64, limine-install (1.41+) registers its own "Limine" firmware entry and puts it
  # first in the boot order. The installer registers Swarmarchy's entry itself, where the user
  # chose, so the hook must not add a second one or reorder the machine's boot list:
  #   EFI_REGISTER=no            no "Limine" firmware entry;
  #   ENABLE_LIMINE_FALLBACK=no  no copy at EFI/BOOT/BOOTAA64.EFI, for which the firmware adds an
  #                              "EFI Hard Drive (<disk serial>)" entry of its own.
  # Not SKIP_UEFI=yes: limine-install then forces the EFI/BOOT copy (SET_LIMINE_AS_FALLBACK).
  if [[ $(uname -m) == "aarch64" ]]; then
    sudo sed -i '/^SKIP_UEFI=/d; /^EFI_REGISTER=/d; /^ENABLE_LIMINE_FALLBACK=/d' /etc/default/limine
    printf '%s\n' 'EFI_REGISTER=no' 'ENABLE_LIMINE_FALLBACK=no' | sudo tee -a /etc/default/limine >/dev/null
  fi

  sudo pacman -S --noconfirm --needed limine-snapper-sync limine-mkinitcpio-hook

  # Only snapshot root — /home is user data; rolling it back loses user work.
  # --no-dbus: the installer runs in a chroot with no snapperd, so the DBus path fails,
  # leaving no /.snapshots and an empty SNAPPER_CONFIGS. limine-snapper-sync then creates
  # its own config from snapper's stock template on first boot: hourly timeline snapshots.
  if [[ ! -f /etc/snapper/configs/root ]]; then
    sudo snapper --no-dbus -c root create-config / || sudo snapper -c root create-config /
  fi
  sudo install -m 0644 $SWARMARCHY_PATH/default/snapper/root /etc/snapper/configs/root
  echo 'SNAPPER_CONFIGS="root"' | sudo tee /etc/conf.d/snapper >/dev/null
  sudo systemctl disable snapper-timeline.timer 2>/dev/null || true
  chrootable_systemctl_enable snapper-cleanup.timer

  # Disable btrfs quotas — full qgroup accounting is a major performance drag
  sudo btrfs quota disable / 2>/dev/null || true

  chrootable_systemctl_enable limine-snapper-sync.service
fi

echo "Re-enabling mkinitcpio hooks..."

# Restore the specific mkinitcpio pacman hooks
if [[ -f /usr/share/libalpm/hooks/90-mkinitcpio-install.hook.disabled ]]; then
  sudo mv /usr/share/libalpm/hooks/90-mkinitcpio-install.hook.disabled /usr/share/libalpm/hooks/90-mkinitcpio-install.hook
fi

if [[ -f /usr/share/libalpm/hooks/60-mkinitcpio-remove.hook.disabled ]]; then
  sudo mv /usr/share/libalpm/hooks/60-mkinitcpio-remove.hook.disabled /usr/share/libalpm/hooks/60-mkinitcpio-remove.hook
fi

echo "mkinitcpio hooks re-enabled"

# Rebuild the initramfs now that every hook config is in place (swarmarchy_hooks.conf above,
# plus drop-ins such as swarmarchy_resume.conf from hibernation.sh).
#
# On x86_64 the limine-mkinitcpio-hook install below does this through its pacman hooks. On
# Arch Linux ARM it does not: the package is usually installed earlier, while preflight had
# the mkinitcpio hooks disabled, so pacman reports it "up to date -- skipping" here and
# nothing rebuilds. The only image left is archinstall's, built before swarmarchy_hooks.conf
# existed -- without `encrypt` -- so an encrypted install waits forever for its root device
# (rootwait) on a black screen. Seen on the Yoga Slim 7x, 2026-11-23.
if [[ $(uname -m) != "x86_64" ]]; then
  # The built-in keyboard on Snapdragon X laptops is I2C HID (i2c_hid_of + i2c_hid), and ALARM
  # builds both as modules that live on the root filesystem. The LUKS passphrase is typed before
  # the root is unlocked, so without them in the initramfs only a USB keyboard (usbhid is built
  # into the kernel) can unlock the laptop. Tested on the Yoga Slim 7x, 2026-11-23: built-in
  # keyboard failed without these, USB worked. ~54 KB.
  if swarmarchy-hw-snapdragon soc &>/dev/null; then
    sudo tee /etc/mkinitcpio.conf.d/swarmarchy_keyboard.conf <<EOF >/dev/null
MODULES+=(i2c_hid_of i2c_hid)
EOF

    # Light the screen inside the initramfs, so the LUKS passphrase prompt is visible instead
    # of a black screen. msm only binds once EVERY DisplayPort output is ready, including the
    # USB-C ones; those wait on the pmic_glink altmode bridges (and the ps883x retimers), and
    # pmic_glink needs qrtr plus the in-kernel PD mapper to initialise. No firmware is needed
    # just for the bridges to register. ~58 KB compressed. Found with devices_deferred in the
    # initramfs and tested on the Yoga Slim 7x, 2026-11-24.
    sudo tee /etc/mkinitcpio.conf.d/swarmarchy_display.conf <<EOF >/dev/null
MODULES+=(pmic_glink pmic_glink_altmode ps883x qrtr qcom_pd_mapper)
EOF
  fi

  sudo mkinitcpio -P

  # Refuse to finish with an image that lacks a runtime hook the config asks for: an
  # unbootable install must fail here, loudly, not at the first boot.
  for hook in encrypt resume; do
    grep -qsE "^HOOKS(\+)?=\(.*\b${hook}\b" /etc/mkinitcpio.conf.d/*.conf /etc/mkinitcpio.conf || continue
    if ! lsinitcpio -a /boot/initramfs-linux.img 2>/dev/null | grep -A1 'Hook run order' | grep -qw "$hook"; then
      echo "Error: /boot/initramfs-linux.img is missing the '$hook' hook after mkinitcpio -P" >&2
      exit 1
    fi
  done
fi

# Installing limine-mkinitcpio-hook above already triggered a full UKI rebuild
# (via 80-limine-efi-deploy.hook + 90-mkinitcpio-install.hook), which writes the
# boot entries into /boot/limine.conf. Only fall back to limine-update if those
# hooks didn't run for some reason — running it unconditionally rebuilds every
# UKI a second time.
# "^/" is any menu entry: CONFIG.md says an entry is a line starting with "/".
# (The previous "^/+" was a basic regex matching a literal "/+", so it never
# matched a plain "/Name" entry.)
if ! grep -q "^/" /boot/limine.conf; then
  sudo limine-update
fi

# Fallback for Arch Linux ARM. limine-entry-tool locates kernels by reading
# /usr/lib/modules/<version>/pkgbase, which mainline Arch's kernel package ships
# and ALARM's linux-aarch64 does not. It therefore finds no kernels, writes no
# entries, and returns success -- leaving a bootloader whose menu says
# "config file contains no valid entries". limine-install also exits early here
# ("The system is not x86_64."). Write a direct kernel entry instead.
if ! grep -q "^/" /boot/limine.conf; then
  echo "No boot entries were generated; writing one directly." >&2

  root_uuid="$(findmnt -no UUID /)"
  root_subvol="$(findmnt -no FSROOT / | sed 's|^/||')"
  kernel=""
  for candidate in /boot/Image /boot/vmlinuz-linux; do
    [[ -f $candidate ]] && { kernel="${candidate#/boot/}"; break; }
  done
  initramfs=""
  for candidate in /boot/initramfs-linux.img /boot/initramfs-linux-fallback.img; do
    [[ -f $candidate ]] && { initramfs="${candidate#/boot/}"; break; }
  done

  if [[ -z $kernel || -z $initramfs || -z $root_uuid ]]; then
    echo "Error: cannot build a boot entry (kernel='$kernel' initramfs='$initramfs' root='$root_uuid')" >&2
    exit 1
  fi

  # Snapdragon boards boot via device tree, not ACPI. global_dtb applies to every
  # entry that does not set its own dtb_path, so any entries generated later
  # inherit it too. swarmarchy-hw-snapdragon prints it relative to /boot (e.g.
  # dtbs/qcom/x1e80100-lenovo-yoga-slim7x.dtb), or nothing on other hardware.
  board_dtb="$(swarmarchy-hw-snapdragon dtb 2>/dev/null || true)"
  if [[ -n $board_dtb ]]; then
    grep -q '^global_dtb:' /boot/limine.conf ||
      sudo sed -i "1i global_dtb: boot():/${board_dtb}" /boot/limine.conf
  fi

  cmdline="root=UUID=${root_uuid} rootflags=subvol=${root_subvol:-@} rw"

  # /etc/default/limine carries the complete option list -- the root= this script
  # scraped out of the ISO's limine.conf, the fixed quiet/splash set from
  # default/limine/default.conf, and any /etc/limine-entry-tool.d drop-ins the
  # hardware fix scripts wrote -- so it is the better source and wins when usable.
  #
  # But root= reaches that file from exactly one place: the `cmdline:` line in the
  # ISO's limine.conf. If that scrape came back empty, the file holds only the fixed
  # options, and the entry below would name no root device. That entry is unbootable
  # yet still satisfies the `grep "^/"` checks, so the install would report success
  # on a machine that cannot start. Fall back to the computed value in that case.
  if [[ -f /etc/default/limine ]]; then
    extracted=$(sed -n 's/^KERNEL_CMDLINE\[default\]+="\(.*\)"$/\1/p' /etc/default/limine | tr '\n' ' ')
    if [[ $extracted == *root=* ]]; then
      cmdline="$extracted"
    else
      echo "Warning: /etc/default/limine names no root device; using the computed cmdline." >&2
    fi
  fi

  sudo tee -a /boot/limine.conf >/dev/null <<ENTRY

/${TARGET_OS_NAME:-Swarmarchy}
    protocol: linux
    path: boot():/${kernel}
    cmdline: ${cmdline}
    module_path: boot():/${initramfs}
ENTRY
fi

if ! grep -q "^/" /boot/limine.conf; then
  echo "Error: failed to add boot entries to /boot/limine.conf" >&2
  exit 1
fi

# A Snapdragon board without its device tree does not start, yet every check above passes.
# Refuse to report success unless the entries can boot it: a global_dtb line and at least one
# linux-protocol entry (the only protocol Limine hands a device tree to).
board_dtb="$(swarmarchy-hw-snapdragon dtb 2>/dev/null || true)"
if [[ -n $board_dtb ]]; then
  if ! grep -q '^global_dtb:' /boot/limine.conf || ! grep -qE '^[[:space:]]*protocol:[[:space:]]*linux[[:space:]]*$' /boot/limine.conf; then
    echo "Error: /boot/limine.conf does not pass the board device tree ($board_dtb) to a linux-protocol entry; this install would not boot" >&2
    exit 1
  fi
fi

if [[ -n $EFI ]] && efibootmgr &>/dev/null; then
  # Remove the archinstall-created Limine entry
  while IFS= read -r bootnum; do
    sudo efibootmgr -b "$bootnum" -B >/dev/null 2>&1
  done < <(efibootmgr | grep -E "^Boot[0-9]{4}\*? Arch Linux Limine" | sed 's/^Boot\([0-9]\{4\}\).*/\1/')
fi
