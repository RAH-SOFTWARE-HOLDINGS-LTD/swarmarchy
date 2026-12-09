#!/bin/bash
# Tests for iso/configs/airootfs/usr/local/bin/swarmarchy-drive-shrink on sparse GPT disk images.
#
# Needs root, loop devices and the live ISO's tools (ntfs-3g, ntfsprogs, e2fsprogs, btrfs-progs,
# parted, util-linux). Without them installed on the host, run it in an Arch Linux ARM container:
#
#   sudo podman run --rm --privileged --network host -v /dev:/dev -v "$PWD":/repo \
#     docker.io/menci/archlinuxarm:latest bash -c '
#       pacman-key --init && pacman-key --populate archlinuxarm
#       pacman --noconfirm --disable-sandbox -Sy ntfs-3g ntfsprogs btrfs-progs e2fsprogs parted
#       /repo/iso/tests/drive-shrink.sh'
#
# HELPER overrides the script under test (used to check that these tests catch a broken helper).

set -uo pipefail

REPO=$(cd "$(dirname "$0")/../.." && pwd)
HELPER=${HELPER:-$REPO/iso/configs/airootfs/usr/local/bin/swarmarchy-drive-shrink}
export SHRINK_HEADROOM_NTFS_MIB=64 SHRINK_HEADROOM_LINUX_MIB=64

WORK=$(mktemp -d /tmp/drive-shrink-test.XXXXXX)
MNT="$WORK/mnt"
mkdir -p "$MNT"
FAILED=0
PASSED=0

cleanup() {
  local l
  mountpoint -q "$MNT" && umount "$MNT"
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

ESP=C12A7328-F81F-11D2-BA4B-00A0C93EC93B
MSR=E3C9E316-0B5C-4DB8-817D-F92DF00215AE
WINRE=DE94BBA4-06D1-4D40-A16A-BFD50179D6AC
DATA=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
LINUX=0FC63DAF-8483-4772-8E79-3D69D8477DE4

# new_disk <name> <size_mib> <sfdisk script lines...> -> prints the loop device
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

size_mib() { echo $(( $(blockdev --getsize64 "$1") / 1048576 )); }
part_start() { cat "/sys/class/block/$(basename "$1")/start"; }

# Fill a mounted filesystem with files and record their checksums.
fill() {
  head -c 150M /dev/urandom >"$MNT/big.bin"
  mkdir -p "$MNT/docs"
  for i in $(seq 1 50); do head -c 4K /dev/urandom >"$MNT/docs/f$i"; done
  (cd "$MNT" && find . -type f ! -name hiberfil.sys -exec sha256sum {} + | sort -k2) >"$WORK/$1.sums"
}
same_files() { (cd "$MNT" && sha256sum --quiet -c "$WORK/$1.sums"); }

# Largest free region on a disk, in MiB, and where it starts.
free_after() {
  parted -ms "$1" unit MiB print free | awk -F: '$5 == "free;" { gsub(/MiB/, ""); if ($4 + 0 > best) { best = $4 + 0; s = $2 + 0 } } END { printf "%d %d\n", s, best }'
}

candidate_line() { "$HELPER" candidates "$1" | awk -F'\t' -v p="$2" '$1 == p'; }

# ── Windows-like disk: ESP, MSR, NTFS filling the disk, recovery at the end ────
test_ntfs() {
  local d p3 p4 line before_start recovery_start free fs_mib
  d=$(new_disk win 3072 "size=100MiB, type=$ESP" "size=16MiB, type=$MSR" \
    "size=2600MiB, type=$DATA" "type=$WINRE") || { fail "ntfs: disk image"; return; }
  p3="${d}p3" p4="${d}p4"
  mkfs.ntfs -Q -L Windows "$p3" >/dev/null 2>&1
  ntfs-3g "$p3" "$MNT" && fill ntfs && umount "$MNT"

  local listed
  listed=$("$HELPER" candidates "$d" | cut -f1 | tr '\n' ' ')
  check "ntfs: only the Windows partition is listed (not ESP, MSR or recovery)" [ "$listed" == "$p3 " ]
  line=$(candidate_line "$d" "$p3")
  check "ntfs: Windows partition is a shrink candidate" [ "$(cut -f6 <<<"$line")" == "ok" ]
  check "ntfs: Windows partition is not offered for deletion" [ "$(cut -f5 <<<"$line")" == "no" ]

  before_start=$(part_start "$p3")
  recovery_start=$(part_start "$p4")
  check "ntfs: shrink to 1600 MiB" "$HELPER" shrink "$p3" 1600
  check "ntfs: partition is 1600 MiB" [ "$(size_mib "$p3")" == "1600" ]
  check "ntfs: partition start unchanged" [ "$(part_start "$p3")" == "$before_start" ]
  check "ntfs: recovery partition untouched" [ "$(part_start "$p4")" == "$recovery_start" ]
  read -r free_start free <<<"$(free_after "$d")"
  check "ntfs: ~1000 MiB freed right after Windows (got ${free} MiB at ${free_start})" \
    [ "$free" -ge 990 ] && [ "$free_start" -ge 1716 ] && [ "$free_start" -le 1718 ]
  fs_mib=$(( $(ntfsresize --info --force --no-progress-bar "$p3" 2>/dev/null |
    sed -nE 's/.*Current volume size: ([0-9]+) bytes.*/\1/p') / 1048576 ))
  check "ntfs: filesystem fills the partition again (${fs_mib} MiB)" [ "$fs_mib" -ge 1598 ]
  ntfs-3g -o ro "$p3" "$MNT" && { check "ntfs: every file intact" same_files ntfs; umount "$MNT"; }

  check "ntfs: refuses to go below the minimum" bash -c "! '$HELPER' shrink '$p3' 200 2>/dev/null"
  check "ntfs: refused shrink left the partition alone" [ "$(size_mib "$p3")" == "1600" ]
  check "ntfs: refuses to delete Windows" bash -c "! '$HELPER' delete '$p3' 2>/dev/null"
}

test_ntfs_refusals() {
  local d p1 line
  d=$(new_disk winref 1024 "size=400MiB, type=$DATA" "type=$DATA") || { fail "refusals: disk image"; return; }
  p1="${d}p1"
  mkfs.ntfs -Q "$p1" >/dev/null 2>&1
  ntfs-3g "$p1" "$MNT" && { printf 'hibr' >"$MNT/hiberfil.sys"; head -c 8K /dev/zero >>"$MNT/hiberfil.sys"; umount "$MNT"; }
  line=$(candidate_line "$d" "$p1")
  check "hibernated Windows is refused with the Fast Startup fix" \
    bash -c "[[ '$(cut -f6 <<<"$line")' == refused && '$(cut -f7 <<<"$line")' == *'Fast startup'* ]]"
  check "hibernated Windows cannot be shrunk" bash -c "! '$HELPER' shrink '$p1' 300 2>/dev/null"

  # A real BitLocker header cannot be faked with a few bytes (blkid validates its metadata), so
  # stand in for blkid and report the type it uses, "BitLocker", for this one partition.
  mkdir -p "$WORK/bin"
  cat >"$WORK/bin/blkid" <<STUB
#!/bin/bash
[[ " \$* " == *" ${d}p2 "* && " \$* " == *" TYPE "* ]] && { echo BitLocker; exit 0; }
exec /usr/bin/blkid "\$@"
STUB
  chmod 755 "$WORK/bin/blkid"
  line=$(PATH="$WORK/bin:$PATH" candidate_line "$d" "${d}p2")
  check "BitLocker is refused with the decryption fix" \
    bash -c "[[ '$(cut -f6 <<<"$line")' == refused && '$(cut -f7 <<<"$line")' == *'Device encryption'* ]]"
}

# ── Linux filesystems: shrink, then delete ─────────────────────────────────────
test_linux() {
  local fs="$1" d p2 line before
  d=$(new_disk "$fs" 3072 "size=100MiB, type=$ESP" "type=$LINUX") || { fail "$fs: disk image"; return; }
  p2="${d}p2"
  case $fs in
    ext4) mkfs.ext4 -q -L data "$p2" ;;
    btrfs) mkfs.btrfs -q -f -L data "$p2" >/dev/null ;;
  esac
  mount "$p2" "$MNT" && fill "$fs" && umount "$MNT"

  line=$(candidate_line "$d" "$p2")
  check "$fs: is a shrink candidate" [ "$(cut -f6 <<<"$line")" == "ok" ]
  check "$fs: is offered for deletion" [ "$(cut -f5 <<<"$line")" == "yes" ]

  mount "$p2" "$MNT"
  check "$fs: mounted partition is refused" bash -c "[[ \$('$HELPER' candidates '$d' | awk -F'\t' '\$1 == \"$p2\" {print \$6}') == refused ]]"
  check "$fs: mounted partition cannot be shrunk" bash -c "! '$HELPER' shrink '$p2' 1800 2>/dev/null"
  umount "$MNT"

  before=$(part_start "$p2")
  check "$fs: shrink to 1800 MiB" "$HELPER" shrink "$p2" 1800
  check "$fs: partition is 1800 MiB" [ "$(size_mib "$p2")" == "1800" ]
  check "$fs: partition start unchanged" [ "$(part_start "$p2")" == "$before" ]
  local fs_mib
  case $fs in
    ext4) fs_mib=$(( $(dumpe2fs -h "$p2" 2>/dev/null | awk -F: '/^Block count/ {b=$2} /^Block size/ {s=$2} END {print b*s}') / 1048576 )) ;;
    btrfs) mount "$p2" "$MNT"; fs_mib=$(( $(btrfs filesystem show --raw "$MNT" | awk '/devid/ {print $4}') / 1048576 )); umount "$MNT" ;;
  esac
  check "$fs: filesystem fills the partition again (${fs_mib} MiB)" [ "$fs_mib" -ge 1798 ]
  mount -o ro "$p2" "$MNT" && { check "$fs: every file intact" same_files "$fs"; umount "$MNT"; }

  check "$fs: delete" "$HELPER" delete "$p2"
  check "$fs: partition is gone" bash -c "! lsblk -rno PATH '$d' | grep -qx '$p2'"
  check "$fs: ESP untouched by delete" [ -b "${d}p1" ]
}

test_ntfs
test_ntfs_refusals
test_linux ext4
test_linux btrfs

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
(( FAILED == 0 ))
