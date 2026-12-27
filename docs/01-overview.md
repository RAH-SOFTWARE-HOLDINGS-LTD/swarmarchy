# Swarmarchy overview

| Doc | What it covers |
|---|---|
| 01-overview.md (this file) | What Swarmarchy is based on, what changed from upstream, how to test it |
| [02-custom-iso.md](./02-custom-iso.md) | Build, flash and run the USB installer |

---

## 1. Based on Omarchy

Swarmarchy is a fork of Omarchy 3.8.2 (DHH's opinionated Arch Linux desktop). It moves
Omarchy from x86_64 + Hyprland to aarch64 + Sway, for the Lenovo Yoga Slim 7x and other
Snapdragon X laptops.

- Swarmarchy is a layer, not an OS. A base Arch Linux ARM install comes first (from the ISO,
  or by hand), then Swarmarchy turns it into the Sway desktop.
- One repository holds both halves:
  - the layer, at the repository root: dotfiles, the swarmarchy-* commands, the package
    manifests and the ordered install scripts
  - the ISO builder, in `iso/` (once the separate omarchy-iso / swarmarchy-iso repository)
- Upstream baseline in this repository's history: commit 8e031516 (2026-05-25), the last
  Omarchy commit before the fork.

---

## 2. What was removed and updated

Scope: the `install/swarmarchy-base.packages` and `install/swarmarchy-other.packages`
manifests, compared with upstream's omarchy-base and omarchy-other lists at 8e031516. Both feed
the post-install and the ISO builder. Everything not listed here was kept as-is; the manifests
are the full list, with a note on every line.

### 2.1 Replaced

- Hyprland
  - Sway
- hypridle, hyprlock, hyprsunset
  - swayidle, swaylock, wlsunset
- hyprpicker, hyprland-guiutils, hyprland-preview-share-picker
  - dropped, no replacement
- xdg-desktop-portal-hyprland
  - xdg-desktop-portal-wlr (screenshots and screen sharing on Sway)
- uwsm
  - dropped; session variables moved to `config/environment.d/sway.conf`
- sddm
  - greetd + greetd-gtkgreet
- alacritty
  - foot
- omarchy-walker
  - walker + the elephant data backend and its providers
- nvim, omarchy-nvim
  - neovim, with your own config
- chromium
  - brave-bin (repacks Brave's official arm64 build)
- obsidian, localsend, mise
  - obsidian-appimage, localsend-bin, mise-bin (prebuilt arm64, no source builds)
- nautilus, sushi, ffmpegthumbnailer, gvfs-mtp, gvfs-smb, gvfs-nfs
  - yazi + ouch (terminal file manager and archive previews)
- gnome-keyring
  - oo7
- pinta
  - mtpaint
- spotify
  - cmus
- ttf-jetbrains-mono-nerd
  - ttf-jetbrains-mono + ttf-nerd-fonts-symbols-mono
- linux-firmware, sof-firmware
  - linux-firmware-qcom, linux-firmware-atheros, linux-firmware-cirrus
- vulkan-intel, vulkan-radeon, vulkan-asahi
  - mesa + vulkan-freedreno (Adreno GPU)
- docker, docker-buildx
  - podman, in the optional containers stack below

### 2.2 Moved to optional stacks

The installer asks before installing these.

| Stack | Manifest | Packages |
|---|---|---|
| Printing | install/swarmarchy-printing.packages | cups, cups-browsed, cups-filters, cups-pdf, system-config-printer, python-gobject |
| Containers | install/swarmarchy-containers.packages | podman, podman-docker, passt, docker-compose |

### 2.3 Removed

Wrong hardware (other CPUs, GPUs and laptops; most don't build on aarch64):

- NVIDIA: nvidia-dkms, nvidia-open-dkms, nvidia-580xx-dkms, nvidia-utils, nvidia-580xx-utils,
  lib32-nvidia-utils, lib32-nvidia-580xx-utils, libva-nvidia-driver, egl-wayland
- Intel: linux-ptl, linux-ptl-headers, thermald, intel-ipu7-camera, intel-lpmd,
  intel-media-driver, libva-intel-driver, libvpl, vpl-gpu-rt
- Apple: apple-bcm-firmware, apple-t2-audio-config, linux-t2, linux-t2-headers, t2fanrd,
  tiny-dfr, macbook12-spi-driver-dkms, asdcontrol
- Other laptops: broadcom-wl, linux-firmware-marvell, asusctl,
  tuxedo-drivers-nocompatcheck-dkms, dell-xps-touchpad-haptics, yt6801-dkms

Heavy or optional apps (reinstall any of them later with swarmarchy-pkg-add):

- Office and media: libreoffice-fresh, obs-studio, kdenlive, gpu-screen-recorder, evince,
  xournalpp, gnome-calculator, gnome-disk-utility, cliamp, imagemagick
- Dev toolchains (install per project, e.g. through mise): clang, llvm, rust, ruby, luarocks,
  jdk-openjdk, dotnet-runtime-9.0, mariadb-libs, postgresql-libs, python-poetry-core,
  github-cli, lazydocker, ufw-docker, claude-code
- Not wanted: 1password-beta, 1password-cli, typora, aether, tobi-try, eza, zoxide, inxi,
  unzip, python-terminaltexteffects, plymouth, fcitx5, fcitx5-gtk, fcitx5-qt, kvantum-qt5,
  qt5-wayland, qt6-wayland, alsa-utils, yay-debug
- Fonts and icons: noto-fonts (comes with sway), noto-fonts-cjk, ttf-ia-writer,
  woff2-font-awesome, yaru-icon-theme, webp-pixbuf-loader

### 2.4 Added

- Desktop: sway, swayidle, swaylock, wlsunset, foot, walker, xdg-desktop-portal-wlr, greetd,
  greetd-gtkgreet
- Screen tools: wf-recorder (screen recording), wtype (typed copy/paste shortcuts)
- Hardware: mesa, vulkan-freedreno, linux-firmware-qcom, linux-firmware-atheros,
  linux-firmware-cirrus, iw
- Apps: brave-bin, obsidian-appimage, localsend-bin, yazi, ouch, cmus, mtpaint
- Cloud storage: rclone + fuse3 (the OneDrive mount)
- Plumbing: libnotify (notify-send, used by about 21 scripts), xdg-user-dirs, xdg-utils,
  comrak (renders the offline manual), oo7, mise-bin

The kernel line in the manifest is still linux. The ISO builder swaps it for Arch Linux ARM's
linux-aarch64, which already ships the Snapdragon X device trees.

### 2.5 Hyprland to Sway: config and scripts

Config files:

| Hyprland (upstream) | Sway (now) |
|---|---|
| config/hypr/hyprland.conf | config/sway/config |
| default/hypr/looknfeel.conf | default/sway/appearance.conf |
| default/hypr/input.conf + config/hypr/input.conf | default/sway/input.conf + config/sway/input.conf |
| default/hypr/windows.conf + apps/* | default/sway/windows.conf |
| default/hypr/autostart.conf | default/sway/autostart.conf |
| default/hypr/bindings/*.conf | default/sway/bindings.conf |
| config/hypr/bindings.conf | config/sway/bindings.conf |
| config/hypr/monitors.conf | config/sway/monitors.conf |
| default/hypr/envs.conf | config/environment.d/sway.conf |
| config/hypr/hypridle.conf | swayidle, started by swarmarchy-swayidle |
| config/hypr/hyprlock.conf | config/swaylock/config |
| Waybar hyprland/workspaces | sway/workspaces |
| Session: uwsm + Hyprland | default/wayland-sessions/swarmarchy.desktop runs swarmarchy-session |

Scripts in `bin/` were ported from hyprctl to swaymsg:

- hyprctl monitors -j
  - swaymsg -t get_outputs
- hyprctl clients / activewindow
  - swaymsg -t get_tree
- hyprctl devices
  - swaymsg -t get_inputs
- hyprctl dispatch X, hyprctl reload
  - swaymsg X, swaymsg reload

Scripts with a compositor in their name were renamed:

- swarmarchy-hyprland-*
  - swarmarchy-wm-*
- swarmarchy-restart-hyprctl, -hypridle, -hyprsunset
  - swarmarchy-restart-sway, -swayidle, -wlsunset
- swarmarchy-refresh-hyprlock
  - swarmarchy-refresh-swaylock

Rewritten:

- swarmarchy-menu: its config, refresh and restart submenus now point at the Sway files
- swarmarchy-menu-keybindings: reads the bindsym lines and their ## comments from both
  bindings.conf files
- swarmarchy-capture-screenrecording: built on wf-recorder
- swarmarchy-wm-monitor-internal-mirror: built on wl-mirror, which it offers to install on
  first use

Dropped (Hyprland-only, no Sway equivalent):

- blur, shadows, rounded corners, animations, inactive-window dimming
- cursor zoom
- per-window transparency, the gaps toggles, workspace layout toggles (dwindle/scrolling)
- the screensaver (it depended on python-terminaltexteffects); idle now locks at 5 minutes
- window groups: approximated with Sway's tabbed/stacking layouts ($mod+g)
- the color picker (it used hyprpicker)

Themes: only tokyo-night is left (the installer default). The theme system itself stays.
Waybar, foot, mako and btop read their colours from the current theme, and
`default/themed/sway.conf.tpl` renders the Sway border colours.

---

## 3. Testing

You need a running Sway session to test the config and scripts. A VM is enough. GPU
acceleration, Wi-Fi, Bluetooth and fingerprint can only be checked on the real laptop.

Already have a Linux box or VM? Skip to step 6. Otherwise, steps 1–5 build a throwaway aarch64
Ubuntu VM with QEMU on Windows-on-ARM.

### 3.1 Build the VM (QEMU via MSYS2)

1. Open the MSYS2 CLANGARM64 shell (the native ARM one) and install QEMU.

   ```bash
   # Run every VM step from this shell.
   pacman -S mingw-w64-clang-aarch64-qemu
   qemu-system-aarch64 --version
   ```

2. Gather the VM files in one folder.

   ```bash
   # Keep everything in ~/vm; it avoids path problems.
   mkdir -p ~/vm && cd ~/vm
   # Firmware image. If the name differs: ls /clangarm64/share/qemu | grep -i aarch64
   cp /clangarm64/share/qemu/edk2-aarch64-code.fd .
   qemu-img create -f raw efivars.img 64M      # UEFI variable store; must be 64M
   qemu-img create -f qcow2 disk.qcow2 60G     # the VM's disk
   # Download the Ubuntu Server arm64 ISO (ubuntu-24.04.X-live-server-arm64.iso) into ~/vm from
   # https://cdimage.ubuntu.com/releases/24.04/release/
   # Should be about 2.5-3 GB; a few KB means the download failed.
   ls -lh ~/vm/ubuntu-*-arm64.iso
   ```

3. Boot the Ubuntu installer.

   ```bash
   # The ISO is attached as a virtio disk with bootindex=0: Ubuntu's ISO boots that way, while
   # a plain -cdrom drops you into the UEFI shell.
   # whpx error? Delete "-accel whpx" (slow software emulation, but always works).
   # Black or broken window? Try "-display sdl" (it can freeze; if so, go back to gtk).
   cd ~/vm
   ISO=$(ls ubuntu-*-arm64.iso | head -1); echo "Booting: $ISO"
   qemu-system-aarch64 \
     -M virt -cpu max -accel whpx -m 6144 -smp 4 \
     -drive if=pflash,format=raw,readonly=on,file=edk2-aarch64-code.fd \
     -drive if=pflash,format=raw,file=efivars.img \
     -device virtio-gpu-pci -display gtk \
     -device qemu-xhci -device usb-kbd -device usb-tablet \
     -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
     -drive if=none,id=hd0,file=disk.qcow2,format=qcow2 \
     -device virtio-blk-pci,drive=hd0,bootindex=1 \
     -drive if=none,id=cd0,format=raw,file="$ISO" \
     -device virtio-blk-pci,drive=cd0,bootindex=0
   ```

4. Install Ubuntu in the VM window.

   ```text
   Accept the defaults and use the whole virtual disk (it is the throwaway disk.qcow2).
   Set a user name and password, and tick "Install OpenSSH server".
   Finish -> Reboot Now -> close the QEMU window.
   ```

5. Start the VM again, without the ISO.

   ```bash
   # Same command as step 3 minus the two cd0 lines.
   cd ~/vm
   qemu-system-aarch64 \
     -M virt -cpu max -accel whpx -m 6144 -smp 4 \
     -drive if=pflash,format=raw,readonly=on,file=edk2-aarch64-code.fd \
     -drive if=pflash,format=raw,file=efivars.img \
     -device virtio-gpu-pci -display gtk \
     -device qemu-xhci -device usb-kbd -device usb-tablet \
     -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
     -drive if=none,id=hd0,file=disk.qcow2,format=qcow2 \
     -device virtio-blk-pci,drive=hd0,bootindex=1
   ```

### 3.2 Apply Swarmarchy and start Sway

6. Log in, then install the Sway packages.

   ```bash
   # Ubuntu names differ: mako is mako-notifier, OCR is tesseract-ocr.
   # walker is not packaged on Ubuntu, so skip the launcher and swarmarchy-menu tests.
   sudo apt update
   sudo apt install -y sway swayidle swaylock foot waybar mako-notifier grim slurp \
     wl-clipboard jq tesseract-ocr brightnessctl playerctl pamixer git xdg-terminal-exec
   ```

7. Clone Swarmarchy and put its configs in place.

   ```bash
   # Needs your latest commits pushed to GitHub. If they aren't, scp the repo in instead.
   git clone https://github.com/RAH-SOFTWARE-HOLDINGS-LTD/swarmarchy.git ~/swarmarchy
   export SWARMARCHY_PATH="$HOME/swarmarchy"; export PATH="$SWARMARCHY_PATH/bin:$PATH"
   mkdir -p ~/.local/share/swarmarchy ~/.config/swarmarchy/current
   ln -sfn "$SWARMARCHY_PATH/default" ~/.local/share/swarmarchy/default
   ln -sfn "$SWARMARCHY_PATH/bin"     ~/.local/share/swarmarchy/bin
   # All configs, the same as install/config/home.sh does.
   cp -r "$SWARMARCHY_PATH/config/"* ~/.config/
   # Generates current/theme/ (waybar.css, foot.ini, mako.ini...) from default/themed/*.tpl.
   # Skip it and Waybar/foot complain about missing files.
   swarmarchy-theme-set "Tokyo Night"
   ```

8. Start Sway from that same shell, so it inherits SWARMARCHY_PATH and PATH.

   ```bash
   sway
   ```

9. Send key combos into Sway. The Windows key doesn't pass through the gtk window, so use the
   QEMU monitor.

   ```text
   Ctrl+Alt+2           open the QEMU monitor
   sendkey meta_l-ret   Super+Enter (type it in the monitor)
   Ctrl+Alt+1           back to the VM screen
   ```

### 3.3 Run the checks

10. Static checks (any machine, no Sway needed).

    ```bash
    cd ~/swarmarchy
    # Every script must parse; prints only failures.
    for f in bin/swarmarchy-*; do bash -n "$f" || echo "SYNTAX FAIL: $f"; done
    # Optional, style only:
    shellcheck bin/swarmarchy-system-lock bin/swarmarchy-launch-or-focus bin/swarmarchy-capture-screenshot
    # Command metadata must be valid:
    bin/swarmarchy commands --check
    ```

11. Key bindings, sent through the QEMU monitor (step 9).

    ```text
    sendkey meta_l-ret        foot opens
    sendkey meta_l-1 / -2     workspace switches; Waybar's workspace number changes
    sendkey meta_l-w          focused window closes
    sendkey meta_l-t          floating toggles
    sendkey meta_l-f          fullscreen toggles
    ```

12. Scripts, in a foot terminal.

    ```bash
    swarmarchy-menu-keybindings --print | head   # lists binds with their descriptions
    swarmarchy-cmd-terminal-cwd                  # prints this terminal's folder
    swarmarchy-capture-screenshot                # drag a region; saved to ~/Pictures and the clipboard
    swarmarchy-system-lock                       # swaylock appears; type your password to unlock
    ```

13. Optional extras.

    ```bash
    swarmarchy-capture-screenrecording           # records a region with wf-recorder
    swarmarchy-toggle-nightlight                 # wlsunset on/off
    swarmarchy-wm-monitor-scaling-cycle
    ```

14. Leave Sway.

    ```bash
    # If steps 10-13 pass, the Sway conversion is sound; what is left is hardware on the real laptop.
    swaymsg exit
    ```

### 3.4 Troubleshooting

- UEFI shell showing only BLK0/BLK1 and no FS0:
  - the ISO is incomplete (should be about 2.7 GB), or it was attached as a CD; use the virtio
    attach from step 3
- whpx error
  - delete -accel whpx
- Black window
  - try -display sdl; if it freezes, go back to gtk
- foot won't open from a binding
  - install xdg-terminal-exec, and start Sway from a shell with SWARMARCHY_PATH and PATH
    exported (step 7)
- "missing waybar.css / foot.ini"
  - you skipped swarmarchy-theme-set in step 7

### 3.5 Hyper-V instead of QEMU (Windows 11 Pro only)

QEMU above is the tested path. On Pro you can use Hyper-V instead:

1. Enable Hyper-V and create a Generation 2 VM.
2. Turn off Secure Boot, or set the template to "Microsoft UEFI CA".
3. Attach the arm64 ISO, install Ubuntu, then continue from step 6.
4. Use the Basic Session (not Enhanced) for Sway.
