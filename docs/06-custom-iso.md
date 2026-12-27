# Build, flash and run the Swarmarchy USB installer (aarch64)

The full runbook for putting Swarmarchy on a Snapdragon X laptop next to Windows.

| Part | What | Where you run it |
|---|---|---|
| [1](#part-1--build-the-iso) | Build the ISO | GitHub Actions (private repository) |
| [2](#part-2--flash-the-usb) | Flash the USB | Any working Linux box |
| [3](#part-3--prepare-windows) | Prepare Windows | The target laptop's Windows |
| [4](#part-4--install) | Install | The target laptop, booted from the USB |
| [A](#appendix-a--make-room-by-hand-ext4) | Make room by hand (ext4) | Live USB, second console |
| [B](#appendix-b--manual-usb-from-the-codelinaro-debian-12-image) | Manual USB from the Codelinaro Debian 12 image (old fallback) | WSL Debian arm64 on Windows |
| [Ref](#reference--supported-boards-snapdragon-x1--x2) | Supported boards | — |

---

## Part 1 — Build the ISO

The ISO is built in GitHub Actions from a **private** repository: it bundles the Qualcomm board
firmware and the AUR packages `brave-bin` and `obsidian-appimage`, none of which may be published.
The one-time setup (two workflow templates, the `firmware/` folder) is in
[`iso/README.md`](../iso/README.md), "Building the ISO in GitHub Actions".

1. In the private repository, run the workflow **Build private ISO (aarch64)** with `from` empty.

2. From the run page (Artifacts, kept 1 day), download the `.iso` and its `.sha256` to
   `~/Downloads`, then check them.

   ```bash
   # Run in the folder holding both files. Must print "OK".
   cd ~/Downloads
   sha256sum -c swarmarchy-*.iso.sha256
   ```

3. **Backup only, when Actions is unavailable:** build the same ISO locally.

   ```bash
   # Writes the ISO into iso/release/ instead of ~/Downloads.
   # Needs SWARMARCHY_FIRMWARE_DIR plus either SWARMARCHY_PRIVATE_REPO or
   # SWARMARCHY_PRIVATE_PKGS_DIR. The script's header explains each one.
   # The result must stay private.
   iso/bin/swarmarchy-iso-make
   ```

---

## Part 2 — Flash the USB

Run these on a working Linux box (your current Arch install), not on the laptop's installer.
You don't need to install anything: `dd`, `lsblk`, `cmp` and `sync` come with
`coreutils`/`util-linux`. The ISO is hybrid-bootable, so a raw `dd` is all it needs (no
`isohybrid`, Ventoy or Etcher).

1. Plug the USB in and find its device name.

   ```bash
   # Take the row with TRAN=usb and RM=1, usually sda.
   # nvme0n1 is the internal disk. Writing there destroys Windows AND Linux.
   # The stick must be 4 GB or larger.
   lsblk -o NAME,SIZE,TRAN,RM,MODEL,MOUNTPOINT
   ```

2. Point a variable at the stick.

   ```bash
   # Change sda to the name from step 1.
   USB=/dev/sda
   ```

3. Select the newest ISO.

   ```bash
   # Check that the date it prints is the build you meant. Old ISOs stay in
   # ~/Downloads and are easy to pick by mistake.
   # For a backup build, use iso/release/swarmarchy-*.iso instead.
   ISO=$(ls -t ~/Downloads/swarmarchy-*.iso | head -1); echo "$ISO"
   ```

4. Unmount anything the desktop auto-mounted from the stick.

   ```bash
   # Unmounts the partitions (sda1, sda2...). The write in step 5 targets the whole device.
   sudo umount ${USB}?* 2>/dev/null || true
   ```

5. Write the ISO to the stick.

   ```bash
   # dd gives no confirmation prompt and no warning. Takes a few minutes.
   # Target the whole device (/dev/sda), never a partition (/dev/sda1).
   # Let it finish: it is done only when it prints its
   # "records in / records out / bytes copied" summary.
   sudo dd if="$ISO" of="$USB" bs=4M conv=fsync oflag=direct status=progress
   ```

6. Flush, then compare the whole stick to the ISO byte for byte.

   ```bash
   # No output means identical. Any output means re-flash (back to step 4); do not boot it.
   # Takes a few minutes. Do it anyway: an interrupted write over an older ISO passes every
   # cheaper check, because the head of the image is written first:
   #   - the label is only year+month (SWARMARCHY_202609), the same across builds
   #   - the UUID sits at 32 KiB, so it reads as the new build even if the write stopped
   #     a gigabyte later, and blkid/lsblk can cache the previous build's UUID
   # Such a stick boots, then fails strangely once it reads the corrupted squashfs.
   sync
   sudo cmp -n $(stat -c%s "$ISO") "$ISO" "$USB"
   ```

---

## Part 3 — Prepare Windows

The installer can shrink Windows for you, but only a Windows it can safely write to. Do these in
the target laptop's Windows first. If one is missing, the installer refuses and says which.

1. Back up anything you cannot lose. Shrinking moves data, and a power cut midway can lose it.

2. Turn off BitLocker / Device encryption and wait until it reports fully decrypted.

   ```powershell
   # GUI: Settings -> Privacy & security -> Device encryption -> Off.
   # New Windows 11 laptops often turn this on by themselves.
   # Check progress in an admin terminal; wait for "Fully Decrypted":
   manage-bde -status
   ```

3. Turn off Fast Startup, then shut down.

   ```text
   Control Panel -> Power Options -> Choose what the power buttons do
     -> untick "Turn on fast startup"
   Then Start -> Power -> Shut down (NOT Restart).
   With Fast Startup on, Windows hibernates instead of shutting down, and its
   partition cannot be touched safely.
   ```

4. **Optional:** shrink Windows yourself instead of letting the installer do it.

   ```text
   Disk Management -> right-click C: -> Shrink Volume
   The installer then simply uses the free space.
   Windows may offer less than you ask for (files it cannot move); the installer's
   own shrink usually gets further.
   ```

5. In the laptop's firmware settings (UEFI/BIOS), turn off **Secure Boot**.

---

## Part 4 — Install

Installs Swarmarchy next to Windows (or another Linux) on the same disk.

1. Boot the USB.

   ```text
   Power on and tap F12 for the Lenovo boot menu, then pick the USB entry.
   - No USB entry? Re-seat the stick and power off fully; the firmware only rescans on a cold boot.
   - A laptop listed in configs/boards.tsv boots straight to the installer.
   - Any other laptop stops at a GRUB menu: pick "Swarmarchy on <your laptop>".
     The DTB name is in brackets.
   ```

2. Stage the Qualcomm firmware. **Only for a board the ISO does not bundle**; the Yoga Slim 7x
   needs nothing here.

   ```text
   Plug in a second stick holding the firmware/ folder made by docs/copy-qcom-firmware.ps1,
   run on THAT laptop's Windows. The blobs are signed per model.
   - The installer scans attached filesystems and puts each blob where the device tree asks.
   - With several copies of one file it takes the newest (manifest LastWriteUtc), and never the
     NPU package's copy (qcnspmcdm*) when another exists.
   - Skipping it still finishes the install, but gives no DP-alt monitors, no audio and
     software rendering until the blobs are added by hand.
   ```

3. Pick the disk, then how to install. The installer shows only the options that are possible:

   | Option | When it appears | What happens |
   |---|---|---|
   | Reinstall over Swarmarchy | A previous install is found (`SWARMBOOT` + `swarmarchy` labels) | Only those two partitions are reformatted |
   | Install alongside into the free space | 21 GiB or more is already free | Nothing existing is touched |
   | Make room: shrink a partition | Windows, ext4 or btrfs with room to spare | It keeps its files and shrinks; Swarmarchy goes in the freed space after it |
   | Make room: delete a partition | ext4 or btrfs only, never Windows | Everything on it is lost |
   | Erase the whole disk | Always | Every other operating system on the disk is lost |

   ```text
   - Partitions that cannot give space are listed above the menu with the reason and the fix,
     e.g. "BitLocker is on" or "Fast Startup is on" (back to Part 3).
   - Shrinking asks how much Swarmarchy gets: 150 GiB default, 21 GiB minimum, and never so much
     that the other system drops below what it needs (Windows keeps 10 GiB above its current use,
     Linux 1 GiB).
   - The confirmation screen lists what is shrunk or deleted, old and new sizes, what Swarmarchy
     gets and what is left alone. Nothing on the disk changes until you confirm.
   - Swarmarchy gets its own 1 GiB boot partition plus a Btrfs root, installs Limine there, and
     appends its firmware boot entry instead of taking over the boot order.
   ```

4. After the install, reboot.

   ```text
   - Windows runs a disk check the first time it starts after being shrunk. That is expected;
     let it finish.
   - Pick Swarmarchy or Windows from the F12 boot menu.
   ```

---

## Appendix A — Make room by hand (ext4)

For when the installer will not shrink an ext4 partition you know is safe to shrink.

1. On the live USB, switch to a second console. The installer owns tty1.

   ```text
   Ctrl+Alt+F2
   ```

2. Find the partition, and make sure it is not mounted.

   ```bash
   # Partition numbers shift between disks and installs; check every time.
   # The examples below use /dev/nvme0n1p3 (partition 3). Change both the name and the 3.
   lsblk -f
   ```

3. Shrink the filesystem first, then the partition, then grow the filesystem back to fit.

   ```bash
   # Filesystem first, partition second. A partition smaller than its filesystem destroys data.
   # resize2fs refuses a filesystem that has not just been checked.
   e2fsck -f /dev/nvme0n1p3
   # Shrink the filesystem to 140G...
   resize2fs /dev/nvme0n1p3 140G
   # ...then the partition to 1 GiB more than that. The leading "," keeps the partition's
   # start, so it keeps its UUID and number.
   echo ',141G' | sfdisk -N 3 --force /dev/nvme0n1
   # Grow the filesystem back to exactly fill the partition, and check it again.
   resize2fs /dev/nvme0n1p3
   e2fsck -f /dev/nvme0n1p3
   ```

4. Confirm the free space, then restart the installer and pick "Install alongside".

   ```bash
   # The "Free Space" line is what the installer will offer.
   parted /dev/nvme0n1 unit GiB print free
   ~/.automated_script.sh
   ```

---

## Appendix B — Manual USB from the Codelinaro Debian 12 image

The old way in, from before the Swarmarchy ISO existed (restored from the deleted
`docs/05-install-on-yoga.md`, last version at commit `c9dd7a2a^`). It follows
[joske's gist](https://gist.github.com/joske/52be3f1e5d0239706cd5a4252606644b): boot the
**Codelinaro Debian 12 installer image**, then use its initrd shell to install Arch Linux ARM by
hand. The gist leaves the USB prep as an exercise; these steps do it.

The result is **one self-contained image** (`usb-single.img`): the Arch rootfs, the Qualcomm
firmware and `fdisk`/`mkfs.ext4` are baked into one large initrd on the image's single FAT boot
partition. That initrd is about 935 MB, so the boot partition grows to about 1.5 GB, and it loads
into RAM (needs 4 GB or more free).

### B1 — Build and flash the image

Run everything in **WSL Debian arm64** on the laptop's Windows, unless a step says otherwise.

1. Download the Codelinaro Debian 12 installer image (linked from joske's gist) into your
   Windows Downloads folder. It is used as `SRC` and never modified.

2. Collect the Qualcomm firmware from Windows. Run in **PowerShell as Administrator**.

   ```powershell
   # Creates C:\firmware\ (reachable from WSL as /mnt/c/firmware).
   # Grabs *.mbn, *.jsn and *dtbs.elf from the DriverStore, plus a MANIFEST.csv.
   # Administrator is needed to read the ACL'd driver folders.
   # The script is docs/copy-qcom-firmware.ps1 in this repository; run it from wherever you saved it.
   .\copy-qcom-firmware.ps1 -Destination C:\
   ```

3. Build a self-contained `fdisk` + `mkfs.ext4` bundle.

   ```bash
   # Binaries + their libraries + the loader, so they run without the busybox initrd's libc.
   mkdir -p ~/initrd-tools && cd ~/initrd-tools
   apt-get download e2fsprogs fdisk
   for d in *.deb; do dpkg-deb -x "$d" extract; done

   mkdir -p opt/tools/bin opt/tools/lib
   cp extract/sbin/fdisk extract/sbin/mke2fs opt/tools/bin/
   for b in opt/tools/bin/fdisk opt/tools/bin/mke2fs; do
     ldd "$b" | grep -o '/[^ ]*\.so[^ ]*' | while read -r l; do cp -Lv "$l" opt/tools/lib/; done
   done
   cp -Lv /lib/ld-linux-aarch64.so.1 opt/tools/lib/

   # Wrappers that pin the bundled loader/libs, so they work as-is at the initrd shell.
   cat > opt/tools/bin/mkfs.ext4 <<'EOF'
   #!/bin/sh
   exec /opt/tools/lib/ld-linux-aarch64.so.1 --library-path /opt/tools/lib /opt/tools/bin/mke2fs -t ext4 "$@"
   EOF
   cat > opt/tools/bin/fdisk.sh <<'EOF'
   #!/bin/sh
   exec /opt/tools/lib/ld-linux-aarch64.so.1 --library-path /opt/tools/lib /opt/tools/bin/fdisk "$@"
   EOF
   chmod +x opt/tools/bin/mkfs.ext4 opt/tools/bin/fdisk.sh
   ```

4. Install the WSL tools, download the Arch rootfs, and point `SRC` at the downloaded image.

   ```bash
   # Replace <you> and <codelinaro> with your Windows user name and the image's file name.
   cd ~
   sudo apt-get install -y util-linux mtools dosfstools cpio gzip
   wget http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz
   SRC=/mnt/c/Users/<you>/Downloads/<codelinaro>.img
   O=$((2048*512))   # byte offset of the image's FAT boot partition (sector 2048)
   ```

5. Pull the original initrd out of the image.

   ```bash
   # mtools' @@offset reads the FAT partition straight out of the image file.
   MTOOLS_SKIP_CHECK=1 mcopy -i "$SRC"@@$O ::/initrd.gz ~/initrd.orig.gz
   ```

6. Bake the big initrd: original initrd + tools + rootfs.

   ```bash
   # sudo keeps the original's /dev nodes, which only root can recreate.
   # Output is about 905 MB.
   rm -rf ~/initrd-baked && mkdir ~/initrd-baked && cd ~/initrd-baked
   sudo sh -c 'zcat ~/initrd.orig.gz | cpio -idmv'
   sudo cp -a ~/initrd-tools/opt .                       # -> /opt/tools/
   sudo cp ~/ArchLinuxARM-aarch64-latest.tar.gz root/    # -> /root/
   sudo sh -c 'find . | cpio -o -H newc | gzip > ~/initrd.baked.gz'
   ```

7. Append the firmware as a second cpio segment.

   ```bash
   # The kernel concatenates initramfs archives, so the firmware can ride as its own segment.
   # cp -r (not -a), so drvfs's 777 permissions and ownership don't carry into the initramfs.
   rm -rf ~/fwseg && mkdir -p ~/fwseg/root && cp -r /mnt/c/firmware ~/fwseg/root/
   ( cd ~/fwseg && find root | cpio -o -H newc 2>/dev/null | gzip ) > ~/fw.cpio.gz
   cat ~/initrd.baked.gz ~/fw.cpio.gz > ~/initrd.final.gz   # about 935 MB
   # Must print 1:
   zcat ~/initrd.final.gz | grep -a -c 'firmware/MANIFEST.csv'
   ```

8. Copy the image's boot files out and swap in the big initrd.

   ```bash
   rm -rf ~/p1extract && mkdir ~/p1extract
   MTOOLS_SKIP_CHECK=1 mcopy -s -i "$SRC"@@$O "::/*" ~/p1extract/
   cp ~/initrd.final.gz ~/p1extract/initrd.gz
   ```

9. Rebuild the boot partition as a larger FAT and copy the files back.

   ```bash
   rm -f ~/p1.img; truncate -s 1500M ~/p1.img
   mkfs.vfat -F32 -n BOOT ~/p1.img
   ( cd ~/p1extract && MTOOLS_SKIP_CHECK=1 mcopy -s -i ~/p1.img boot boot.cat dtb EFI gtk initrd.gz linux :: )
   ```

10. Assemble the whole-disk image.

    ```bash
    # One MBR partition, type 83, bootable, starting at sector 2048.
    rm -f ~/usb-single.img
    SECT=$(( $(stat -c%s ~/p1.img) / 512 ))
    truncate -s $(( (2048 + SECT) * 512 )) ~/usb-single.img
    printf 'label: dos\nunit: sectors\nstart=2048, size=%s, type=83, bootable\n' "$SECT" | sfdisk ~/usb-single.img
    dd if=~/p1.img of=~/usb-single.img bs=512 seek=2048 conv=notrunc status=progress
    ```

11. Check the image and copy it to Windows.

    ```bash
    # The listing must include linux and initrd.gz.
    MTOOLS_SKIP_CHECK=1 mdir -i ~/usb-single.img@@$O ::
    cp ~/usb-single.img /mnt/c/Users/<you>/Downloads/usb-single.img
    ```

12. Flash `usb-single.img` to the stick. Use **one** of these.

    ```text
    On Windows, with Rufus:
      Device -> the USB stick
      Boot selection -> SELECT -> Downloads\usb-single.img
      START -> when asked, choose "Write in DD Image mode" (accept DD/MBR)
    ```

    ```bash
    # On Linux, the same dd routine as Part 2 with the image instead of the ISO.
    # Find the stick (TRAN=usb, RM=1). nvme0n1 is the internal disk.
    lsblk -o NAME,SIZE,TRAN,RM,MODEL,MOUNTPOINT
    USB=/dev/sda                     # change to the name from lsblk
    IMG=~/Downloads/usb-single.img
    sudo umount ${USB}?* 2>/dev/null || true
    sudo dd if="$IMG" of="$USB" bs=4M conv=fsync oflag=direct status=progress
    sync
    # No output means identical:
    sudo cmp -n $(stat -c%s "$IMG") "$IMG" "$USB"
    ```

13. **If the flashed stick has no drive letter in Windows:** that's expected. The partition is
    MBR type `0x83` (Linux), so Windows doesn't assign it a letter. Fix it with one of these:

    ```powershell
    # Assign a letter (admin PowerShell). <N> is the disk number from Disk Management.
    Set-Partition -DiskNumber <N> -PartitionNumber 1 -NewDriveLetter E
    # Not visible at all? It may still be attached to WSL; detach it:
    usbipd detach --busid <BUSID>
    ```

    ```bash
    # Or, from Linux/WSL, flip the type byte to FAT so it auto-mounts on every plug-in.
    # Revert with 83 instead of c.
    sudo sfdisk --part-type /dev/sdX 1 c
    ```

### B2 — Install Arch Linux ARM from the stick's initrd shell

Target layout (adds to the disk, never wipes it):

| Partition | What to do |
|---|---|
| ESP (the existing Windows EFI partition) | Reuse it, mount at `/boot/efi`, **never format it** |
| `/boot` | A folder on the root partition, not its own partition |
| Root `/` | One new **ext4** partition in the free space |
| Swap | None; Swarmarchy sets up zram |

Skip LUKS on this first install. You are root at the initrd shell, so there is no `sudo`.

14. Boot the stick.

    ```text
    Secure Boot off (Part 3 step 5). Make free space first (Part 3 step 4).
    Power on, tap F12, pick the USB. It loads the ~1.5 GB initrd into RAM, then drops to a shell.
    ```

15. Identify the disks. Never guess.

    ```bash
    # lsblk is usually missing in this shell; use these instead.
    cat /proc/partitions                        # every disk and partition
    blkid                                       # UUID / LABEL / TYPE of each
    /opt/tools/bin/fdisk.sh -l /dev/nvme0n1     # best overview; find the "EFI System" partition
    # The USB is a separate disk. Set these two to match what you saw:
    NVME=/dev/nvme0n1                           # internal drive
    ESP=${NVME}p1                               # existing Windows ESP: reuse, never format
    ```

16. Connect to Wi-Fi.

    ```bash
    # The interface name varies (wlP4p1s0 vs wlP5p1s0); take it from `ip link`.
    ip link
    wpa_passphrase "SSID" "PASSWORD" > /etc/wpa_supplicant.conf
    # Runs in the foreground. Once it prints CTRL-EVENT-CONNECTED, leave it running.
    wpa_supplicant -i wlP4p1s0 -c /etc/wpa_supplicant.conf
    ```

17. In a second console (`Fn+Alt+F2`), get an address and test the connection.

    ```bash
    dhcpcd -4 wlP4p1s0                  # or: dhclient wlP4p1s0
    ip addr show wlP4p1s0               # want an "inet" line
    ping -c3 1.1.1.1
    # Stuck? `wpa_cli -i wlP4p1s0 status`, then read wpa_state:
    #   COMPLETED              -> Wi-Fi link is fine; the problem is DHCP
    #   4WAY_HANDSHAKE_FAILED  -> wrong password
    #   INACTIVE               -> the config file has no valid network block
    ```

18. Create and format the new root partition.

    ```bash
    # In fdisk: n (new) in the free space, accept the defaults, then w (write).
    /opt/tools/bin/fdisk.sh "$NVME"
    cat /proc/partitions                # find the NEW partition number (nvme0n1pN)
    ROOT=${NVME}p6                      # <-- change p6 to the partition you just created
    # Formats ONLY the new root. NEVER run this on $ESP.
    /opt/tools/bin/mkfs.ext4 "$ROOT"
    ```

19. Mount the new root and the ESP, then extract the Arch rootfs onto it.

    ```bash
    mount "$ROOT" /mnt
    # Must show the new partition's size on the NVMe, not tmpfs. If it says tmpfs, stop:
    # extracting now would fill RAM.
    df -h /mnt
    mkdir -p /mnt/boot/efi && mount "$ESP" /mnt/boot/efi
    # busybox tar cannot decompress .gz itself, so pipe it through gunzip.
    cd /mnt && gunzip -c /root/ArchLinuxARM-aarch64-latest.tar.gz | tar -xpf -
    ```

20. Copy the Qualcomm firmware onto the new root.

    ```bash
    # Baked into the initrd at /root/firmware. Copy the whole tree; the driver loads only
    # what the device tree names, and dmesg reports anything missing after boot.
    mkdir -p /mnt/lib/firmware/qcom
    cp -a /root/firmware/* /mnt/lib/firmware/qcom/
    ```

21. Chroot into the new system.

    ```bash
    # Carry DNS in so pacman works inside the chroot.
    cp /etc/resolv.conf /mnt/etc/resolv.conf
    for d in dev proc sys run; do mount --rbind /$d /mnt/$d; done
    chroot /mnt /bin/bash
    ```

22. Base configuration (inside the chroot).

    ```bash
    # Arch's resolv.conf can be a dangling symlink; replace it with a real file.
    rm -f /etc/resolv.conf && printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf
    # Set the real date and time, or pacman-key fails.
    date -s "YYYY-MM-DD HH:MM:SS"
    pacman-key --init && pacman-key --populate archlinuxarm
    # The installer's old kernel has no Landlock, so pacman needs --disable-sandbox.
    pacman -Syyu --disable-sandbox
    ln -sf /usr/share/zoneinfo/<Region>/<City> /etc/localtime && hwclock --systohc
    # Uncomment your locale in /etc/locale.gen first (e.g. en_US.UTF-8 UTF-8).
    locale-gen && echo "LANG=en_US.UTF-8" > /etc/locale.conf
    echo yoga > /etc/hostname
    passwd                                    # root password
    useradd -mG wheel <you> && passwd <you>
    # Uncomment the line "%wheel ALL=(ALL:ALL) ALL".
    EDITOR=nano visudo
    ```

23. Write `/etc/fstab` from the partition UUIDs (inside the chroot).

    ```bash
    # Change p6 / p1 to your root and ESP. The ESP is vfat. /boot gets no line (it is on root).
    ROOT_UUID=$(blkid -s UUID -o value /dev/nvme0n1p6)
    ESP_UUID=$(blkid -s UUID -o value /dev/nvme0n1p1)
    cat > /etc/fstab <<EOF
    UUID=$ROOT_UUID /         ext4 defaults          0 1
    UUID=$ESP_UUID  /boot/efi vfat defaults,noatime  0 2
    EOF
    cat /etc/fstab
    ```

24. Install the kernel, bootloader tools and NetworkManager (inside the chroot).

    ```bash
    pacman -S --disable-sandbox linux-aarch64 linux-firmware mkinitcpio grub efibootmgr networkmanager sudo
    # Kernel Image and the Yoga DTB must now be in /boot:
    ls /boot && ls /boot/dtbs/qcom/ | grep yoga
    # Start NetworkManager on next boot, so Wi-Fi works without step 16 again.
    ln -s /usr/lib/systemd/system/NetworkManager.service \
          /etc/systemd/system/multi-user.target.wants/
    ```

25. Leave the chroot, unmount and reboot.

    ```bash
    exit
    # Step 19 left this shell inside /mnt, which would keep it busy.
    cd /
    umount -R /mnt
    reboot
    ```

### B3 — First boot, then make it boot by itself

`grub-mkconfig` won't write a `devicetree` line, and the installer can't write EFI variables. So
boot by hand once from the USB's GRUB, then save the same recipe from inside the booted Arch.

26. Boot Arch by hand from the USB's GRUB console.

    ```text
    F12 -> the USB again -> at the GRUB menu press c for a console.
    Find the partition holding /boot/Image:  ls   then   ls (hd0,gptN)/boot/
    Type these lines, changing gpt6 / nvme0n1p6 to your root partition:

    set root=(hd0,gpt6)
    insmod ext2
    linux /boot/Image root=/dev/nvme0n1p6 rw pd_ignore_unused clk_ignore_unused fw_devlink=off efi=novamap cma=128M rootwait loglevel=7
    initrd /boot/initramfs-linux.img
    devicetree /boot/dtbs/qcom/x1e80100-lenovo-yoga-slim7x.dtb
    boot

    Black screen? That is GPU firmware, not a broken install. Retype the linux line with
    nomodeset added to reach a console, and fix graphics later.
    ```

27. Log in as your user, then install GRUB to the ESP and register a boot entry.

    ```bash
    # EFI variables work here (they didn't in the installer).
    sudo grub-install --target=arm64-efi --efi-directory=/boot/efi --removable
    # -p 1 is the ESP's partition number.
    sudo efibootmgr -c -d /dev/nvme0n1 -p 1 -L "Arch Linux" -l '\EFI\BOOT\BOOTAA64.EFI'
    ```

28. Save the boot recipe as a hand-written `/boot/grub/grub.cfg`.

    ```bash
    # The same lines you typed in step 26. Written by hand because grub-mkconfig and
    # 40_custom both drop the devicetree line. Change p6 to your root partition.
    ROOT_UUID=$(blkid -s UUID -o value /dev/nvme0n1p6)
    sudo tee /boot/grub/grub.cfg >/dev/null <<EOF
    set timeout=3
    menuentry "Arch Linux ARM (Yoga Slim 7x)" {
        insmod ext2
        search --no-floppy --set=root --file /boot/Image
        linux /boot/Image root=UUID=$ROOT_UUID rw pd_ignore_unused clk_ignore_unused fw_devlink=off efi=novamap cma=128M rootwait loglevel=7
        initrd /boot/initramfs-linux.img
        devicetree /boot/dtbs/qcom/x1e80100-lenovo-yoga-slim7x.dtb
    }
    EOF
    sudo reboot
    ```

29. **Only if F12 shows no Arch entry:** register it once from Windows, in an elevated `cmd`.

    ```bat
    bcdedit /copy {bootmgr} /d "Arch"
    REM  Use the {GUID} the previous command prints in the next two lines.
    bcdedit /set {GUID} path \EFI\BOOT\BOOTAA64.EFI
    bcdedit /set {fwbootmgr} displayorder {GUID} /addfirst
    ```

    You now have plain Arch aarch64 that boots by itself with networking. Windows is untouched
    (F12 -> Windows Boot Manager).

### B4 — Apply Swarmarchy on top

30. Get online with NetworkManager.

    ```bash
    # If wpa_supplicant from step 16 is still running anywhere, stop it first;
    # the two fight over the interface.
    sudo systemctl enable --now NetworkManager
    nmcli device wifi connect "SSID" password "PASSWORD"
    ping -c3 1.1.1.1
    # ping 1.1.1.1 works but names don't resolve? Fix DNS:
    #   sudo rm -f /etc/resolv.conf && echo 'nameserver 1.1.1.1' | sudo tee /etc/resolv.conf
    ```

31. Clone Swarmarchy and run its installer.

    ```bash
    # master branch (the old doc used rename-swarmarchy; that branch no longer exists).
    # Runs six phases, handles AUR (yay, walker...) and the greetd + tuigreet login.
    git clone https://github.com/RAH-SOFTWARE-HOLDINGS-LTD/swarmarchy.git ~/.local/share/swarmarchy
    source ~/.local/share/swarmarchy/install.sh
    # When it finishes: reboot, log in, and you are in Sway.
    sudo reboot
    ```

---

## Reference — Supported boards (Snapdragon X1 / X2)

The ISO boots every Snapdragon X laptop that the stock ALARM `linux-aarch64` ships a device tree
for: 32 DTBs as of 7.3.3 (`x1e*`, `x1p*`, `hamoa`, `purwa`, `glymur`, `mahua`, without the `-el2`
variants). **Only the Yoga Slim 7x has been booted.** Every other board is untested.

| Step | Where | What it does |
|---|---|---|
| Pick the DTB | `configs/grub/grub.cfg` + generated `boards-match.cfg` | GRUB reads SMBIOS Manufacturer/Product Name. A row in `configs/boards.tsv` boots its DTB straight away. No match: a menu of every DTB. |
| Remember it | `swarmarchy.devicetree=` on the live cmdline | `swarmarchy-hw-snapdragon dtb` returns it to the installer. |
| Boot args + DTB | `.automated_script.sh`, `install/login/limine-snapper.sh` | Both call `swarmarchy-hw-snapdragon cmdline` / `dtb`. Nothing names a board. |
| Firmware | `swarmarchy-stage-qcom-firmware` | Places every file the DT's `firmware-name` properties request, from the private bundle or a `copy-qcom-firmware.ps1` stick. |

### Adding or fixing a board

1. Regenerate the board table from a dtbloader checkout.

   ```bash
   # dtbloader: https://github.com/TravMurav/dtbloader (BSD-3).
   # Joins dtbloader's per-machine `fwupdtool hwids` dumps to its DTB list.
   # Lenovo matches on the 4-character machine type (^83ED); other vendors match exactly.
   # Rows whose DTB the kernel does not ship are skipped with a build warning
   # (9 of 31 as of dtbloader b1bf23e, mostly name mismatches like sp12 vs sp12in);
   # those machines still boot from the GRUB menu.
   # builder/ and configs/ (here and in the table above) are under iso/ in this repository.
   cd ~/.local/share/swarmarchy/iso
   builder/import-dtbloader-boards.py <dtbloader> <commit> > configs/boards.tsv
   ```

2. Or add a hand-made row below the `# --- local rows below ---` marker in `configs/boards.tsv`.

   ```text
   Columns: vendor  product_re  dtb  name  auto  verified  source
   ```

3. Set `verified=yes` on a row once someone has booted the ISO on that board.

### Bundled firmware

The private repository's `firmware/` folder is laid out by DT firmware folder, so one ISO can
carry several boards and each gets only its own blobs. Loose files at the top are ignored, with a
log line saying so.

```bash
# On the board, prints the exact folder it wants, e.g. x1e80100/LENOVO/83ED/
# (which then holds e.g. qcadsp8380.mbn).
swarmarchy-hw-snapdragon firmware
```
