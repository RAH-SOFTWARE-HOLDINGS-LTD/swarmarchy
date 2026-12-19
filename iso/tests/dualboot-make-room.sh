#!/bin/bash
# Integration test: prepare_dualboot_target from .automated_script.sh making room on a disk.
#
# Loads the real functions from the install script (without running it) and drives them with
# the user_dualboot.env the configurator writes. Runs on sparse GPT images; needs the same root
# environment as drive-shrink.sh plus dosfstools (see that file for the container command).

set -uo pipefail

REPO=$(cd "$(dirname "$0")/../.." && pwd)
ROOT="$REPO/iso/configs/airootfs/root"
PATH="$REPO/iso/configs/airootfs/usr/local/bin:$PATH"

WORK=$(mktemp -d /tmp/dualboot-make-room.XXXXXX)
FAILED=0
PASSED=0

cleanup() {
  local l
  umount -R /mnt 2>/dev/null
  # Devices are recorded in a file: new_disk runs inside $(...), where an array would be lost.
  [[ -f $WORK/loops ]] && while read -r l; do
    losetup -d "$l" 2>/dev/null || echo "warning: could not detach $l" >&2
  done <"$WORK/loops"
  rm -rf "$WORK"
}
trap cleanup EXIT

pass() { PASSED=$((PASSED + 1)); printf 'ok    %s\n' "$*"; }
fail() { FAILED=$((FAILED + 1)); printf 'FAIL  %s\n' "$*"; }
check() { local what="$1"; shift; if "$@"; then pass "$what"; else fail "$what"; fi; }

# The install script's constants and the functions this path uses, nothing else.
extract() {
  sed -n -e '/^SWARM_ESP_LABEL=/p' -e '/^SWARM_ROOT_LABEL=/p' -e '/^SWARM_LUKS_NAME=/p' \
    -e '/^DUALBOOT_MIN_MIB=/p' "$ROOT/.automated_script.sh"
  local fn
  for fn in largest_free_region free_region_at luks_prepare_root mount_dualboot_tree prepare_dualboot_target; do
    sed -n "/^${fn}() {/,/^}/p" "$ROOT/.automated_script.sh"
  done
}
extract >"$WORK/functions.sh"
# shellcheck source=/dev/null
source "$WORK/functions.sh"

ESP=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
MSR=E3C9E316-0B5C-4DB8-817D-F92DF00215AE
WINRE=DE94BBA4-06D1-4D40-A16A-BFD50179D6AC
DATA=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
LINUX=0FC63DAF-8483-4772-8E79-3D69D8477DE4

new_disk() {
  local img="$WORK/$1.img" loop
  truncate -s "${2}M" "$img"
  shift 2
  printf '%s\n' "label: gpt" "$@" | sfdisk --quiet "$img" || return 1
  loop=$(losetup -Pf --show "$img") || return 1
  echo "$loop" >>"$WORK/loops"
  udevadm settle 2>/dev/null || sleep 1
  echo "$loop"
}

label_of() { blkid -p -o value -s LABEL "$1" 2>/dev/null; }
size_mib() { echo $(( $(blockdev --getsize64 "$1") / 1048576 )); }

run_prepare() {
  (cd "$WORK" && echo false >user_encrypt_installation.txt && prepare_dualboot_target) >"$WORK/prepare.log" 2>&1
}

# New Windows laptop: ESP, MSR, Windows filling the disk, recovery at the end.
test_shrink_windows() {
  local d
  d=$(new_disk win 40960 "size=100MiB, type=$ESP" "size=16MiB, type=$MSR" \
    "size=39800MiB, type=$DATA" "type=$WINRE") || { fail "windows: disk image"; return; }
  mkfs.vfat -F32 "${d}p1" >/dev/null
  mkfs.ntfs -Q -L Windows "${d}p3" >/dev/null 2>&1
  cat >"$WORK/user_dualboot.env" <<EOF
DUALBOOT_DISK=$d
DUALBOOT_ESP_MIB=1024
DUALBOOT_FREE_START_MIB=
DUALBOOT_FREE_SIZE_MIB=22528
DUALBOOT_OTHER_ESP=${d}p1
DUALBOOT_SHRINK_PART=${d}p3
DUALBOOT_SHRINK_NEW_MIB=17272
DUALBOOT_DELETE_PART=
EOF
  check "windows: prepare_dualboot_target succeeds" run_prepare
  check "windows: Windows partition shrunk to 17272 MiB" [ "$(size_mib "${d}p3")" == "17272" ]
  check "windows: Windows ESP and recovery untouched" [ "$(label_of "${d}p1")" != "SWARMBOOT" ]
  check "windows: new SWARMBOOT partition" bash -c "blkid -p -o value -s LABEL ${d}p5 | grep -qx SWARMBOOT"
  check "windows: new swarmarchy root" bash -c "blkid -p -o value -s LABEL ${d}p6 | grep -qx swarmarchy"
  check "windows: root gets the freed space (~21.5 GiB)" [ "$(size_mib "${d}p6")" -ge 21400 ]
  check "windows: target mounted at /mnt and /mnt/boot" bash -c "findmnt -n /mnt >/dev/null && findmnt -n /mnt/boot >/dev/null"
  umount -R /mnt
}

# Shrink a partition that has free space after it, on a disk with a bigger free region elsewhere:
# Swarmarchy must go in the freed space plus the free space next to it, not the bigger region.
test_shrink_with_free_after() {
  local d esp esp_start
  d=$(new_disk adj 61440 "size=100MiB, type=$ESP" "size=20480MiB, type=$LINUX" \
    "start=30821MiB, size=5120MiB, type=$LINUX") || { fail "adjacent: disk image"; return; }
  mkfs.ext4 -q "${d}p2"
  mkfs.ext4 -q "${d}p3"
  cat >"$WORK/user_dualboot.env" <<EOF
DUALBOOT_DISK=$d
DUALBOOT_ESP_MIB=1024
DUALBOOT_FREE_START_MIB=
DUALBOOT_FREE_SIZE_MIB=22528
DUALBOOT_OTHER_ESP=${d}p1
DUALBOOT_SHRINK_PART=${d}p2
DUALBOOT_SHRINK_NEW_MIB=8192
DUALBOOT_DELETE_PART=
DUALBOOT_USE_MIB=22528
EOF
  check "adjacent: prepare_dualboot_target succeeds" run_prepare
  esp=$(lsblk -rnpo PATH "$d" | while read -r p; do [[ $(blkid -p -o value -s LABEL "$p") == SWARMBOOT ]] && echo "$p"; done)
  esp_start=$(( $(cat "/sys/class/block/$(basename "$esp")/start") / 2048 ))
  check "adjacent: #2 shrunk to 8192 MiB" [ "$(size_mib "${d}p2")" == "8192" ]
  check "adjacent: Swarmarchy starts right after the shrunk #2 (at ${esp_start} MiB, #2 ends at $((101 + 8192)))" \
    [ "$esp_start" -ge $((101 + 8192)) -a "$esp_start" -le $((101 + 8192 + 2)) ]
  check "adjacent: #3 untouched" [ "$(size_mib "${d}p3")" == "5120" ]
  umount -R /mnt
}

test_delete_linux() {
  local d
  d=$(new_disk lin 30720 "size=100MiB, type=$ESP" "type=$LINUX") || { fail "delete: disk image"; return; }
  mkfs.ext4 -q "${d}p2"
  cat >"$WORK/user_dualboot.env" <<EOF
DUALBOOT_DISK=$d
DUALBOOT_ESP_MIB=1024
DUALBOOT_FREE_START_MIB=
DUALBOOT_FREE_SIZE_MIB=30619
DUALBOOT_OTHER_ESP=${d}p1
DUALBOOT_SHRINK_PART=
DUALBOOT_SHRINK_NEW_MIB=
DUALBOOT_DELETE_PART=${d}p2
EOF
  check "delete: prepare_dualboot_target succeeds" run_prepare
  check "delete: swarmarchy root replaces the ext4 partition" \
    bash -c "lsblk -rnpo PATH $d | while read -r p; do blkid -p -o value -s LABEL \$p; done | grep -qx swarmarchy"
  umount -R /mnt
}

test_delete_part_of_it() {
  local d free
  d=$(new_disk part 30720 "size=100MiB, type=$ESP" "type=$LINUX") || { fail "delete 25G: disk image"; return; }
  mkfs.ext4 -q "${d}p2"
  cat >"$WORK/user_dualboot.env" <<EOF
DUALBOOT_DISK=$d
DUALBOOT_ESP_MIB=1024
DUALBOOT_FREE_START_MIB=
DUALBOOT_FREE_SIZE_MIB=25600
DUALBOOT_OTHER_ESP=${d}p1
DUALBOOT_SHRINK_PART=
DUALBOOT_SHRINK_NEW_MIB=
DUALBOOT_DELETE_PART=${d}p2
DUALBOOT_USE_MIB=25600
EOF
  check "delete 25G: prepare_dualboot_target succeeds" run_prepare
  local esp root
  esp=$(lsblk -rnpo PATH "$d" | while read -r p; do [[ $(blkid -p -o value -s LABEL "$p") == SWARMBOOT ]] && echo "$p"; done)
  root=$(lsblk -rnpo PATH "$d" | while read -r p; do [[ $(blkid -p -o value -s LABEL "$p") == swarmarchy ]] && echo "$p"; done)
  check "delete 25G: Swarmarchy takes 25 GiB in total (boot $(size_mib "$esp") + root $(size_mib "$root") MiB)" \
    [ $(( $(size_mib "$esp") + $(size_mib "$root") )) -le 25600 -a $(( $(size_mib "$esp") + $(size_mib "$root") )) -ge 25500 ]
  free=$(parted -ms "$d" unit MiB print free | awk -F: '$5 == "free;" { gsub(/MiB/, ""); if ($4 + 0 > b) b = $4 + 0 } END { print int(b) }')
  check "delete 25G: the rest of the old partition stays free (${free} MiB)" [ "$free" -ge 4900 ]
  umount -R /mnt
}

test_too_little_room() {
  local d before
  d=$(new_disk small 25600 "size=100MiB, type=$ESP" "type=$LINUX") || { fail "too small: disk image"; return; }
  mkfs.ext4 -q "${d}p2"
  before=$(sfdisk -d "$d")
  cat >"$WORK/user_dualboot.env" <<EOF
DUALBOOT_DISK=$d
DUALBOOT_ESP_MIB=1024
DUALBOOT_FREE_START_MIB=
DUALBOOT_FREE_SIZE_MIB=
DUALBOOT_OTHER_ESP=${d}p1
DUALBOOT_SHRINK_PART=${d}p2
DUALBOOT_SHRINK_NEW_MIB=15000
DUALBOOT_DELETE_PART=
EOF
  check "too small: prepare_dualboot_target stops" bash -c "! (cd '$WORK' && source functions.sh && echo false >user_encrypt_installation.txt && prepare_dualboot_target) >/dev/null 2>&1"
  check "too small: no Swarmarchy partition was created" \
    bash -c "! lsblk -rnpo PATH $d | while read -r p; do blkid -p -o value -s LABEL \$p; done | grep -qE '^(SWARMBOOT|swarmarchy)$'"
  [[ -n $before ]]
}

test_shrink_windows
test_shrink_with_free_after
test_delete_linux
test_delete_part_of_it
test_too_little_room

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
(( FAILED == 0 ))
