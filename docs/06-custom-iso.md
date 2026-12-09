# Build, flash and run the Swarmarchy USB installer (aarch64)

## Building the ISO

The ISO is built in GitHub Actions from a **private** repository: it bundles the Qualcomm board
firmware and the AUR packages `brave-bin` and `obsidian-appimage`, none of which may be published.
The setup (two workflow templates, the `firmware/` folder) is in
[`iso/README.md`](../iso/README.md), "Building the ISO in GitHub Actions".

- Run **Build private ISO (aarch64)** in that repository; download the `.iso` and its `.sha256`
  from the run page (kept 1 day) and check it: `sha256sum -c swarmarchy-*.iso.sha256`.
- Backup when Actions is unavailable: `iso/bin/swarmarchy-iso-make` builds the same ISO locally
  into `iso/release/` (see its header for the two settings it needs).

---

## Flashing the USB

Run these on a working Linux box (your current Arch install) — not on the Yoga's installer.

**Nothing to install.** `dd`, `lsblk` and `sync` come with `coreutils`/`util-linux`. The ISO is
hybrid-bootable (`DOS/MBR boot sector`), so a raw `dd` is all it needs — no `isohybrid`, no Ventoy,
no Etcher.

1. **Plug the USB in, then find its device name**

   ```sh
   lsblk -o NAME,SIZE,TRAN,RM,MODEL,MOUNTPOINT
   ```

   - Take the row with `TRAN=usb` and `RM=1` — usually `/dev/sda`.
   - `nvme0n1` is the internal disk. Writing there destroys Windows *and* Linux.
   - Needs a 4 GB stick or larger.

2. **Point a variable at it, editing `sda` to match step 1**

   ```sh
   USB=/dev/sda
   ```

3. **Select the newest ISO**

   ```sh
   ISO=$(ls -t ~/Downloads/swarmarchy-*.iso | head -1); echo "$ISO"
   ```

   - It echoes what it picked — check the date is the build you meant. Old ISOs stay in that
     directory and are easy to grab by mistake. A backup build is in `iso/release/` instead.

4. **Unmount anything the desktop auto-mounted from the stick**

   ```sh
   sudo umount ${USB}?* 2>/dev/null || true
   ```

   - Unmount the *partitions*; the write targets the whole device.

5. **Write it**

   ```sh
   sudo dd if="$ISO" of="$USB" bs=4M conv=fsync oflag=direct status=progress
   ```

   - Takes a few minutes. `dd` does not ask for confirmation and does not warn.
   - Target the whole device (`/dev/sda`), never a partition (`/dev/sda1`).

6. **Flush, then verify the whole image byte for byte**

   ```sh
   sync
   sudo cmp -n $(stat -c%s "$ISO") "$ISO" "$USB"
   ```

   - **Silence means identical.** Any output means re-flash; do not boot it.
   - Takes a few minutes. Do it anyway — see below for why nothing cheaper works.
   - `dd` must be allowed to finish. It prints a `records in / records out / bytes copied`
     summary when it is genuinely done; interrupting it leaves a stick that still looks bootable.

   A partial rewrite over an older ISO passes every cheap check, because the head of the image is
   written first and correctly:

   - The **label** is only year and month (`SWARMARCHY_202609`) — identical across builds.
   - The **UUID** lives in the volume descriptor at 32 KiB, so it reads as the new build even when
     the write stopped a gigabyte later. `blkid`/`lsblk` also cache it, and the cache survives a
     rewrite, so a correct stick can report the *previous* build's UUID. `blkid -p` bypasses the
     cache but still only proves the first 32 KiB landed.
   - The result is a stick holding the head of one ISO and the tail of another. It boots, then
     fails strangely once it reads the corrupted squashfs.

Then continue with §"Running the installer" below.


---

## Supported boards (Snapdragon X1 / X2)

The ISO is no longer Yoga-only. Every Snapdragon X laptop the stock ALARM `linux-aarch64` ships a
device tree for can boot it. That is 32 DTBs as of 7.3.3: `x1e*`, `x1p*`, `hamoa`, `purwa`,
`glymur`, `mahua`, with the `-el2` variants left out. **Only the Yoga Slim 7x has been booted.**
Every other board is untested.

How the pieces fit:

| Step | Where | What it does |
|---|---|---|
| Pick the DTB | `configs/grub/grub.cfg` + generated `boards-match.cfg` | GRUB reads SMBIOS Manufacturer/Product Name. A row in `configs/boards.tsv` boots its DTB straight away. No match: a menu of every DTB. |
| Remember it | `swarmarchy.devicetree=` on the live cmdline | `swarmarchy-hw-snapdragon dtb` returns it to the installer. |
| Boot args + DTB | `.automated_script.sh`, `install/login/limine-snapper.sh` | Both call `swarmarchy-hw-snapdragon cmdline` / `dtb`. Nothing names a board. |
| Firmware | `swarmarchy-stage-qcom-firmware` | Places every file the DT's `firmware-name` properties request, from the private bundle or a `copy-qcom-firmware.ps1` stick. |

**Adding or fixing a board:**
- **Regenerate the table** from a dtbloader checkout:
  `builder/import-dtbloader-boards.py <dtbloader> <commit> > configs/boards.tsv`.
  - dtbloader is <https://github.com/TravMurav/dtbloader>, BSD-3.
  - It joins dtbloader's per-machine `fwupdtool hwids` dumps to its DTB list.
  - Lenovo matches on the 4-character machine type (`^83ED`); other vendors match exactly.
- **Add a hand-made row** below the `# --- local rows below ---` marker. Columns:
  `vendor`, `product_re`, `dtb`, `name`, `auto`, `verified`, `source`.
- **Rows whose DTB the kernel does not ship are skipped** with a build warning. As of dtbloader
  `b1bf23e`, 9 of 31 are skipped, mostly name mismatches such as `sp12` vs `sp12in`. Those
  machines still boot from the menu.
- **Mark a row `verified=yes`** once someone has booted the ISO on it.

**Bundled firmware:** the private repository's `firmware/` folder is laid out by DT
firmware dir, e.g. `x1e80100/LENOVO/83ED/qcadsp8380.mbn`, so one ISO can carry several boards and
each only ever gets its own blobs. Loose files at the top are ignored, with a log line saying so.
Run `swarmarchy-hw-snapdragon firmware` on a board to see the exact dir it wants.

## Running the installer

Installs Swarmarchy next to Windows (or another Linux) on the same disk. Assumes a USB already
flashed with `swarmarchy-<date>-aarch64-master.iso`.

### Before you start, in Windows

The installer can shrink Windows for you, but only a Windows it can safely write to. Do these
first; the installer tells you which one is missing if it refuses.

- **Back up** anything you cannot lose. Shrinking moves data; a power cut midway can lose it.
- **Turn off BitLocker / Device encryption** and wait until it reports fully decrypted:
  Settings → Privacy & security → Device encryption, or `manage-bde -status` in an admin
  terminal. New Windows 11 laptops often turn this on by themselves.
- **Turn off Fast Startup:** Control Panel → Power Options → Choose what the power buttons do →
  untick "Turn on fast startup". Then **Shut down** (not Restart). With Fast Startup on, Windows
  hibernates instead of shutting down and its partition cannot be touched safely.
- **Or shrink it in Windows instead:** Disk Management → right-click `C:` → Shrink Volume. The
  installer then simply uses the free space. Windows may offer less than you asked for (files it
  cannot move); the installer's own shrink usually gets further.

### Install

1. **Boot the USB**

   Power on and tap `F12` for the Lenovo boot menu, then pick the USB entry.

   - Secure Boot must be off in the laptop's firmware settings.
   - No USB entry? Re-seat the stick and retry — the firmware only rescans on a cold boot.
   - A laptop in `configs/boards.tsv` boots straight to the installer, as before. Any other laptop
     stops at a GRUB menu: pick **"Swarmarchy on <your laptop>"**. The DTB name is in brackets.

2. **Stage the Qualcomm firmware (only for a board the ISO does not bundle)**

   The ISO carries the firmware of every board in the private repository's `firmware/`, so the
   Yoga needs nothing here. For another board, plug in a stick holding the `firmware/` directory
   from `copy-qcom-firmware.ps1`, run on **that** laptop's Windows. The blobs are signed per model.

   - The installer scans attached filesystems for it and places each blob at the path the board's
     device tree names.
   - When Windows has several copies of a name, it takes the newest by the manifest's
     `LastWriteUtc`, and never the NPU package's (`qcnspmcdm*`) when another copy exists.
   - Skip it and the install still finishes — you just get no DP-alt monitors, no audio and
     software rendering until the blobs are added by hand.

3. **Pick the disk, then how to install**

   The installer looks at the disk and offers only what is possible on it:

   | Option | When it appears | What happens |
   |---|---|---|
   | Reinstall over Swarmarchy | A previous install is found (`SWARMBOOT` + `swarmarchy` labels) | Only those two partitions are reformatted |
   | Install alongside into the free space | 21 GiB or more is already free | Nothing existing is touched |
   | Make room: shrink a partition | Windows, ext4 or btrfs with room to spare | It keeps its files and shrinks; Swarmarchy goes in the space freed after it |
   | Make room: delete a partition | ext4 or btrfs only, never Windows | Everything on it is lost |
   | Erase the whole disk | Always | Every other operating system on the disk is lost |

   - Partitions that cannot give space are listed above the menu with the reason and the fix,
     for example "BitLocker is on" or "Fast Startup is on".
   - **Shrinking** asks how much Swarmarchy gets: 150 GiB by default, at least 21 GiB, and never
     so much that the other system drops below what it needs (Windows keeps 10 GiB above its
     current use, Linux 1 GiB).
   - The confirmation screen lists exactly what is shrunk or deleted, the old and new size, what
     Swarmarchy gets and what is left alone. Nothing on the disk changes until you confirm and
     the install starts.
   - Swarmarchy gets its own 1 GiB boot partition plus a Btrfs root, installs Limine there, and
     appends its firmware boot entry rather than taking over the boot order.

4. **After the install**

   - **Windows runs a disk check** the first time it starts after being shrunk. That is expected;
     let it finish.
   - Pick Swarmarchy or Windows from the `F12` boot menu.

### Appendix: making room by hand (ext4)

For when the installer will not shrink a partition you know is safe to shrink. Run these from a
second console on the live USB (`Ctrl+Alt+F2`; the installer owns tty1), on an unmounted
partition, then run `~/.automated_script.sh` and pick "Install alongside".

```sh
lsblk -f                                         # find the partition; numbers shift, check every time
e2fsck -f /dev/nvme0n1p3                         # resize2fs refuses an unchecked filesystem
resize2fs /dev/nvme0n1p3 140G                    # filesystem first...
echo ',141G' | sfdisk -N 3 --force /dev/nvme0n1  # ...then the partition, 1 GiB larger
resize2fs /dev/nvme0n1p3                         # grow back to exactly the partition
e2fsck -f /dev/nvme0n1p3
parted /dev/nvme0n1 unit GiB print free          # the free line is what the installer offers
```

- **Filesystem first, partition second.** A partition smaller than its filesystem destroys data.
- The leading `,` keeps the partition's start; the partition keeps its UUID and number.
