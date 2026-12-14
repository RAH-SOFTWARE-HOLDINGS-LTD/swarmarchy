#!/bin/bash
# Tests the configurator's install-choice screens: how swarmarchy-drive-shrink's candidates
# become menu entries, the size prompt, what a choice sets for user_dualboot.env, and the
# before/after table of the confirmation screen. Loads the real functions from the
# configurator, with gum, the disk and the helper stubbed. No root, loop devices or disks.

set -uo pipefail

REPO=$(cd "$(dirname "$0")/../.." && pwd)
CONFIGURATOR=${CONFIGURATOR:-$REPO/iso/configs/airootfs/root/configurator}
WORK=$(mktemp -d /tmp/configurator-make-room.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
FAILED=0
PASSED=0
pass() { PASSED=$((PASSED + 1)); printf 'ok    %s\n' "$*"; }
fail() { FAILED=$((FAILED + 1)); printf 'FAIL  %s\n' "$*"; }
check() { local what="$1"; shift; if "$@"; then pass "$what"; else fail "$what"; fi; }

# A function is either one line ("name() { ...; }") or runs to the next line that is "}".
extract() {
  awk -v fn="$1" '
    !on && index($0, fn "() {") == 1 { if ($0 ~ /}[[:space:]]*$/) { print; exit } on = 1 }
    on { print; if ($0 == "}") exit }' "$CONFIGURATOR"
}
{
  sed -n -e '/^MIN_DUALBOOT_MIB=/p' -e '/^DUALBOOT_ESP_MIB=/p' -e '/^ESP_TYPE_GUID=/p' "$CONFIGURATOR"
  for fn in fmt_g ceil_g swarm_min_gib ram_gib print_disk_table render_change_table install_mode_form swarm_size_form; do
    extract "$fn"
  done
} >"$WORK/functions.sh"
# shellcheck source=/dev/null
source "$WORK/functions.sh"

# Stubs. LAYOUT is the disk (disk_layout's output), CANDIDATES the helper's output, FREE the
# largest free region, PICK a substring of the menu entry to choose, SIZES the comma-separated
# answers to the size prompt, in order.
step() { echo "STEP: $*"; }
notice() { :; }
abort() { echo "ABORT" >&2; exit 1; }
find_previous_swarmarchy() { :; }
find_existing_esp() { echo /dev/vda1; }
disk_layout() { printf '%b' "$LAYOUT"; }
largest_free_region() { [[ -n ${FREE:-} ]] && echo "$FREE"; }
dualboot_possible() { [[ -n ${FREE:-} ]] && (( $(awk '{print $3}' <<<"$FREE") >= MIN_DUALBOOT_MIB + DUALBOOT_ESP_MIB )); }
swarmarchy-drive-shrink() { printf '%b' "$CANDIDATES"; }
gum() {
  case $1 in
    choose)
      cat >"$WORK/menu"
      grep -F -m1 "$PICK" "$WORK/menu"
      ;;
    input)
      # Runs inside $(...), so the remaining answers live in a file, not a variable.
      echo "$*" >>"$WORK/prompts"
      head -1 "$WORK/sizes"
      sed -i 1d "$WORK/sizes"
      ;;
    style) shift; while [[ $1 == --* ]]; do shift 2; done; echo "$*" >>"$WORK/styled" ;;
  esac
}

# Disk: ESP, a 476 GiB Windows partition (needs 130 GiB), a refused BitLocker one, an 80 GiB ext4.
LAYOUT='1\t100\t1\t/dev/vda1\tvfat\tSYSTEM\n101\t487424\t3\t/dev/vda3\tntfs\tWindows\n487525\t102400\t4\t/dev/vda4\tBitLocker\t-\n589925\t81920\t5\t/dev/vda5\text4\t-\n'
WIN=$'/dev/vda3\tntfs\t487424\t133120\tno\tok\tWindows\n'
LOCKED=$'/dev/vda4\tBitLocker\t102400\t0\tno\trefused\tBitLocker is on: in Windows, turn off Device encryption\n'
EXT=$'/dev/vda5\text4\t81920\t2048\tyes\tok\tLinux (ext4)\n'
disk=/dev/vda
RAM=$(( ($(awk '/MemTotal/ {print $2}' /proc/meminfo) + 1048575) / 1048576 ))

run() { : >"$WORK/styled"; : >"$WORK/prompts"; tr ',' '\n' <<<"$SIZES" >"$WORK/sizes"; install_mode_form >"$WORK/screen"; }

# ── Menu ──────────────────────────────────────────────────────────────────────
CANDIDATES="$WIN$LOCKED$EXT" FREE="" PICK="Shrink #3" SIZES="150,"
run
check "table lists every partition with its device" grep -qE '^  3 +vda3 +476\.0G +ntfs +Windows$' "$WORK/screen"
check "menu: shrink Windows" grep -qx 'Shrink #3 (ntfs 476.0G, needs 130G for its files) and install after it' "$WORK/menu"
check "menu: delete ext4" grep -qx 'Delete #5 (ext4 80.0G) and install in its place' "$WORK/menu"
check "menu: no deleting Windows" bash -c "! grep -q 'Delete #3' '$WORK/menu'"
check "menu: erase" grep -qx 'Erase the whole disk' "$WORK/menu"
check "menu: no 'Make room' wording left" bash -c "! grep -qi 'make room' '$WORK/menu'"
check "BitLocker is listed under Not available with the fix" grep -q '^  #4 BitLocker: BitLocker is on: in Windows, turn off Device encryption' "$WORK/styled"
check "shrink: mode and action" [ "$install_mode:$dualboot_action" == "dualboot:shrink" ]
check "shrink: Swarmarchy gets 150 GiB" [ "$dualboot_free_size_mib" == "153600" ]
check "shrink: Windows partition becomes 326 GiB" [ "$dualboot_shrink_new_mib" == "333824" ]
check "shrink: partition and number recorded" [ "$dualboot_shrink_part:$dualboot_target_num" == "/dev/vda3:3" ]

# ── Size prompt ───────────────────────────────────────────────────────────────
check "size: title names the partition" grep -qx 'STEP: Shrink #3 (ntfs 476.0G)' "$WORK/screen"
check "size: says where Swarmarchy goes" grep -qx 'Swarmarchy goes in the space freed directly after #3.' "$WORK/styled"
check "size: minimum line" grep -qE '^  Minimum +21G   what Swarmarchy needs: 1G boot \+ 20G root$' "$WORK/screen"
check "size: maximum line" grep -qE '^  Maximum +346G   476G minus the 130G needed for the files in #3$' "$WORK/screen"
check "size: hibernation uses this computer's memory" grep -q "Hibernation needs $((21 + RAM))G or more: 21G + ${RAM}G for this computer's memory." "$WORK/styled"
check "size: prompt offers max" grep -q 'Space for Swarmarchy (21-346, or "max")>' "$WORK/prompts"

CANDIDATES="$WIN" FREE="" PICK="Shrink #3" SIZES="10,9999,abc,200,"
run
check "size: rejects too small, too large and non-numbers, then takes 200" [ "$dualboot_free_size_mib" == "204800" ]

CANDIDATES="$WIN" FREE="" PICK="Shrink #3" SIZES="MAX,"
run
check "size: max takes the exact maximum (Windows left with exactly what it needs)" [ "$dualboot_shrink_new_mib" == "133120" ]

CANDIDATES="$WIN$EXT" FREE="" PICK="Delete #5" SIZES="200,50,"
run
check "delete: action, partition and number recorded" [ "$dualboot_action:$dualboot_delete_part:$dualboot_target_num" == "delete:/dev/vda5:5" ]
check "delete: rejects more than the partition, takes 50" [ "$dualboot_free_size_mib" == "51200" ]
check "delete: maximum is all of the partition" grep -qE '^  Maximum +80G   all of #5$' "$WORK/screen"

CANDIDATES="$WIN" FREE="477000 490000 13000" PICK="Erase" SIZES=""
run
check "erase stays a whole-disk install" [ "$install_mode" == "erase" ]
check "13 GiB of free space alone is not offered" bash -c "! grep -q 'free space' '$WORK/menu'"

LAYOUT='1\t100\t1\t/dev/vda1\tvfat\tSYSTEM\n101\t102400\t2\t/dev/vda2\text4\t-\n102501\t40960\tFREE\t-\t-\t-\n'
CANDIDATES="" FREE="102501 143461 40960" PICK="Install in" SIZES=""
run
check "menu: free space named by the partition before it" grep -qx 'Install in the 40.0G of free space after #2' "$WORK/menu"
check "table shows the free region" grep -qE '^  - +FREE SPACE +40\.0G' "$WORK/screen"
LAYOUT='1\t100\t1\t/dev/vda1\tvfat\tSYSTEM\n101\t487424\t3\t/dev/vda3\tntfs\tWindows\n'

CANDIDATES=$'/dev/vda3\tntfs\t40960\t30720\tno\tok\tWindows\n' FREE="" PICK="Erase" SIZES=""
run
check "a partition that cannot spare 21 GiB is explained, not offered" \
  bash -c "! grep -q 'Shrink' '$WORK/menu' && grep -q '#3 Windows: too full' '$WORK/styled'"

CANDIDATES="" FREE="" PICK="" SIZES=""
rm -f "$WORK/menu"
run
check "nothing to offer: no menu, straight to erase" bash -c "[[ ! -e '$WORK/menu' && '$install_mode' == erase ]]"

# ── Confirmation table (the Test A disk) ──────────────────────────────────────
TESTA='1\t387\t1\t/dev/nvme0n1p1\tvfat\tSYSTEM\n389\t209000\t2\t/dev/nvme0n1p2\tntfs\tWindows\n209389\t142950\t3\t/dev/nvme0n1p3\text4\t-\n352339\t71680\t4\t/dev/nvme0n1p4\tbtrfs\ttestbtrfs\n424019\t64307\t5\t/dev/nvme0n1p5\text4\ttestext4\n'
order() { awk 'NR > 1 { print $1 }' "$WORK/table" | tr '\n' ' '; }

printf '%b' "$TESTA" | render_change_table shrink /dev/nvme0n1p4 30720 40960 true >"$WORK/table"
check "shrink table in disk order: 1 2 3 4 6 7 5 (got: $(order))" [ "$(order)" == "1 2 3 4 6 7 5 " ]
check "shrink table: #4 70.0G -> 30.0G, files kept" grep -qE '^  4 +70\.0G btrfs +testbtrfs +30\.0G btrfs +testbtrfs +shrunk, files kept$' "$WORK/table"
check "shrink table: new 1.0G boot" grep -qE '^  6 +- +1\.0G vfat +SWARMBOOT +new: Swarmarchy boot$' "$WORK/table"
check "shrink table: new 39.0G encrypted root" grep -qE '^  7 +- +39\.0G btrfs +swarmarchy +new: Swarmarchy \(encrypted\)$' "$WORK/table"
check "shrink table: #5 unchanged" grep -qE '^  5 +62\.8G ext4 +testext4 +62\.8G ext4 +testext4 +unchanged$' "$WORK/table"

printf '%b' "$TESTA" | render_change_table delete /dev/nvme0n1p5 0 64307 false >"$WORK/table"
check "delete-all table reuses the freed number: 1 2 3 4 5 5 6 (got: $(order))" [ "$(order)" == "1 2 3 4 5 5 6 " ]
check "delete table: #5 deleted" grep -qE '^  5 +62\.8G ext4 +testext4 +- +DELETED: everything on it is lost$' "$WORK/table"
check "delete-all table: nothing left free, root not encrypted" \
  bash -c "! grep -q 'left free' '$WORK/table' && grep -qE 'new: Swarmarchy$' '$WORK/table'"

printf '%b' "$TESTA" | render_change_table delete /dev/nvme0n1p5 0 30720 true >"$WORK/table"
check "delete 30G table: the rest of #5 is left free" grep -qE '^  - +32\.8G FREE SPACE +left free$' "$WORK/table"

printf '%b' '1\t100\t1\t/dev/vda1\tvfat\tSYSTEM\n101\t102400\t2\t/dev/vda2\text4\t-\n102501\t40960\tFREE\t-\t-\t-\n' |
  render_change_table free 102501 0 40960 true >"$WORK/table"
check "free table: the free region becomes boot + root (got: $(order))" [ "$(order)" == "1 2 - 3 4 " ]

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
(( FAILED == 0 ))
