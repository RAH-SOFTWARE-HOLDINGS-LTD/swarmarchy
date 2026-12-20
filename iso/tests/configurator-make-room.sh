#!/bin/bash
# Tests the configurator's install-choice steps: make room (shrink / delete, planned only), choose
# the unallocated space, and the before/after table of the confirmation screen. Loads the real
# functions from the configurator, with gum, the disk and the helper stubbed. No root, loop
# devices or disks.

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
  sed -n -e '/^MIN_DUALBOOT_MIB=/p' -e '/^DUALBOOT_ESP_MIB=/p' "$CONFIGURATOR"
  for fn in region_name fmt_g ceil_g swarm_min_gib ram_gib planned_layout print_disk_table pad \
    install_mode_form shrink_size_form choose_region render_change_table; do
    extract "$fn"
  done
} >"$WORK/functions.sh"
# shellcheck source=/dev/null
source "$WORK/functions.sh"

# Stubs. LAYOUT is the disk (disk_layout's output), CANDIDATES the helper's output, PICKS the
# menu entries to choose in order (substrings, comma-separated), SIZES the answers to the size
# prompt in order. Every menu shown is appended to menus, with a "----" line after it.
step() { echo "STEP: $*"; }
notice() { :; }
abort() { echo "ABORT" >&2; exit 1; }
find_previous_swarmarchy() { :; }
find_existing_esp() { echo /dev/vda1; }
lsblk() { echo 0; }
disk_layout() { printf '%b' "$LAYOUT"; }
swarmarchy-drive-shrink() { printf '%b' "$CANDIDATES"; }
gum() {
  local header=""
  case $1 in
    choose)
      [[ ${2:-} == "--header" ]] && header=$3
      cat >"$WORK/menu"
      { echo "HEADER: $header"; cat "$WORK/menu"; echo "----"; } >>"$WORK/menus"
      local pick
      pick=$(head -1 "$WORK/picks")
      sed -i 1d "$WORK/picks"
      [[ -n $pick ]] || return 1
      grep -F -m1 "$pick" "$WORK/menu"
      ;;
    input)
      echo "$*" >>"$WORK/prompts"
      head -1 "$WORK/sizes"
      sed -i 1d "$WORK/sizes"
      ;;
    style) shift; while [[ $1 == --* ]]; do shift 2; done; echo "$*" >>"$WORK/styled" ;;
  esac
}

run() {
  : >"$WORK/styled"; : >"$WORK/prompts"; : >"$WORK/menus"
  tr ',' '\n' <<<"$PICKS" >"$WORK/picks"
  tr ',' '\n' <<<"$SIZES" >"$WORK/sizes"
  install_mode_form >"$WORK/screen"
}
# The n-th menu shown (1-based).
menu() { awk -v n="$1" '/^----$/ { c++; next } c == n - 1' "$WORK/menus"; }
in_menu() { menu "$1" | grep -qxF -- "$2"; }
export WORK
export -f menu in_menu
disk=/dev/vda
RAM=$(( ($(awk '/MemTotal/ {print $2}' /proc/meminfo) + 1048575) / 1048576 ))
HIB=$((21 + RAM))

# ── 1. A 500GB SSD that is all Windows ───────────────────────────────────────
WINDISK='1\t260\t1\t/dev/vda1\tvfat\tSYSTEM\n261\t16\t2\t/dev/vda2\t-\t-\n277\t487014\t3\t/dev/vda3\tntfs\tWindows\n487291\t1024\t4\t/dev/vda4\tntfs\tWinRE\n'
WIN=$'/dev/vda3\tntfs\t487014\t133120\tno\tok\tWindows\n'
LAYOUT=$WINDISK CANDIDATES=$WIN PICKS="Shrink #3,Continue,of unallocated space" SIZES="150"
run
check "windows: step 1 says no unallocated space is big enough" grep -qx 'HEADER: No unallocated space is big enough for Swarmarchy (needs 21G). Make room:' "$WORK/menus"
check "windows: step 1 offers shrinking Windows" in_menu 1 'Shrink #3 (ntfs 475.6G, needs 130G for its files)'
check "windows: Windows is never offered for deletion" bash -c "! grep -q 'Delete #3' '$WORK/menus'"
check "windows: no Continue before there is room" bash -c "! menu 1 | grep -q Continue" 
check "windows: table lists every partition" grep -qE '^  3 +vda3 +475\.6G +ntfs +Windows$' "$WORK/screen"
check "windows: size prompt explains the maximum" grep -qE '^  Maximum +345G   476G minus the 130G needed for the files in #3$' "$WORK/screen"
check "windows: hibernation uses this computer's memory" grep -qF "Hibernation needs ${HIB}G or more: 21G + ${RAM}G for this computer's memory." "$WORK/styled"
check "windows: after shrinking, the planned table shows the freed space" \
  grep -qE '^  - +UNALLOCATED +150\.0G +planned: freed from #3$' "$WORK/screen"
check "windows: after shrinking, the planned table shows #3 shrunk" \
  grep -qE '^  3 +vda3 +325\.6G +ntfs +Windows +planned: shrunk from 475\.6G$' "$WORK/screen"
check "windows: step 1 again offers Continue first" bash -c "menu 2 | sed -n 2p | grep -qx 'Continue: choose where to install Swarmarchy'"
check "windows: step 1 again offers Undo" in_menu 2 'Undo the planned changes'
check "windows: step 2 offers the 150G between #3 and #4" in_menu 3 '150.0G of unallocated space between #3 and #4'
check "windows: step 2 can go back" in_menu 3 'Back: make more room'
check "windows: result" [ "$install_mode|$dualboot_shrink_plan|$dualboot_delete_plan|$dualboot_free_size_mib|$dualboot_ntfs_shrunk" == "dualboot|/dev/vda3:$((487014 - 153600))||153600|1" ]

dualboot_base_layout=$(printf '%b' "$WINDISK")
render_change_table true >"$WORK/table"
order() { awk 'NR > 1 { print $1 }' "$WORK/table" | tr '\n' ' '; }
check "windows table: order 1 2 3 5 6 4 (got: $(order))" [ "$(order)" == "1 2 3 5 6 4 " ]
check "windows table: #3 shrunk, files kept" grep -qE '^  3 +475\.6G ntfs +Windows +325\.6G ntfs +Windows +shrunk, files kept$' "$WORK/table"
check "windows table: Swarmarchy takes the whole 150G" grep -qE '^  6 +- +149\.0G btrfs +swarmarchy +new: Swarmarchy \(encrypted\)$' "$WORK/table"
check "windows table: recovery unchanged" grep -qE '^  4 +1\.0G ntfs +WinRE +1\.0G ntfs +WinRE +unchanged$' "$WORK/table"

# ── 2. 300GB Windows and 200GB ArchLinux ─────────────────────────────────────
ARCHDISK='1\t260\t1\t/dev/vda1\tvfat\tSYSTEM\n261\t16\t2\t/dev/vda2\t-\t-\n277\t285082\t3\t/dev/vda3\tntfs\tWindows\n285359\t1024\t4\t/dev/vda4\tntfs\tWinRE\n286383\t201932\t5\t/dev/vda5\text4\tArchLinux\n'
ARCH=$'/dev/vda3\tntfs\t285082\t133120\tno\tok\tWindows\n/dev/vda5\text4\t201932\t40960\tyes\tok\tLinux (ext4)\n'
LAYOUT=$ARCHDISK CANDIDATES=$ARCH PICKS="Delete #5,Continue,of unallocated space" SIZES=""
run
check "arch: step 1 offers deleting ArchLinux" in_menu 1 'Delete #5 (ext4 197.2G, ArchLinux): everything on it is lost'
check "arch: and shrinking it" in_menu 1 'Shrink #5 (ext4 197.2G, needs 40G for its files)'
check "arch: and shrinking Windows" in_menu 1 'Shrink #3 (ntfs 278.4G, needs 130G for its files)'
check "arch: the deleted partition becomes planned unallocated space" \
  grep -qE '^  - +UNALLOCATED +197\.2G +planned: #5 \(ArchLinux\) deleted$' "$WORK/screen"
check "arch: a deleted partition is no longer offered" bash -c "! menu 2 | grep -q '#5'"
check "arch: step 2 offers the space at the end of the disk" in_menu 3 '197.2G of unallocated space at the end of the disk'
check "arch: result" [ "$install_mode|$dualboot_delete_plan|$dualboot_shrink_plan|$dualboot_free_size_mib" == "dualboot|/dev/vda5||201932" ]
dualboot_base_layout=$(printf '%b' "$ARCHDISK")
render_change_table false >"$WORK/table"
check "arch table: #5 deleted, then the new 5 and 6 (got: $(order))" [ "$(order)" == "1 2 3 4 5 5 6 " ]
check "arch table: deleted" grep -qE '^  5 +197\.2G ext4 +ArchLinux +- +DELETED: everything on it is lost$' "$WORK/table"
check "arch table: unencrypted root of 196.2G" grep -qE '^  6 +- +196\.2G btrfs +swarmarchy +new: Swarmarchy$' "$WORK/table"

# ── 3. This laptop now: 40G unallocated, #4, 72.8G unallocated ───────────────
NOW='1\t1\t1\t/dev/vda1\tvfat\tSYSTEM\n389\t208977\t2\t/dev/vda2\tntfs\tWindows\n209366\t142999\t3\t/dev/vda3\text4\t-\n352365\t40960\tFREE\t-\t-\t-\n393325\t20480\t4\t/dev/vda4\text4\ttestdelete\n413805\t74581\tFREE\t-\t-\t-\n'
T4=$'/dev/vda3\text4\t142999\t102400\tyes\tok\tLinux (ext4)\n/dev/vda4\text4\t20480\t100\tyes\tok\tLinux (ext4)\n'
LAYOUT=$NOW CANDIDATES=$T4 PICKS="Delete #4,Continue,of unallocated space" SIZES=""
run
check "now: step 1 already offers Continue" bash -c "menu 1 | sed -n 2p | grep -qx 'Continue: choose where to install Swarmarchy'"
check "now: deleting #4 merges the space on both sides into one region" \
  grep -qE '^  - +UNALLOCATED +132\.8G +planned: #4 \(testdelete\) deleted$' "$WORK/screen"
check "now: step 2 offers the one 132.8G region" in_menu 3 '132.8G of unallocated space at the end of the disk'
check "now: and nothing else but Back" [ "$(menu 3 | grep -vc '^HEADER')" == "2" ]
check "now: Swarmarchy takes all of it" [ "$dualboot_free_start_mib|$dualboot_free_size_mib" == "352365|$((40960 + 20480 + 74581))" ]
dualboot_base_layout=$(printf '%b' "$NOW")
render_change_table true >"$WORK/table"
check "now table: both unallocated regions are used (got: $(order))" [ "$(order)" == "1 2 3 - 4 - 4 5 " ]
check "now table: root is 131.8G" grep -qE '^  5 +- +131\.8G btrfs +swarmarchy' "$WORK/table"

LAYOUT=$NOW CANDIDATES=$T4 PICKS="Continue,between #3 and #4" SIZES=""
run
check "now: without deleting, the 40G between #3 and #4 can be chosen" [ "$dualboot_free_size_mib|$dualboot_delete_plan" == "40960|" ]
check "now: and it is marked too small for hibernation when it is" \
  bash -c "(( 40 >= $HIB )) || grep -qxF '40.0G of unallocated space between #3 and #4 (too small for hibernation)' '$WORK/menus'"

# ── Undo, back, refusals, the size prompt ────────────────────────────────────
LAYOUT=$WINDISK CANDIDATES=$WIN PICKS="Shrink #3,Undo,Erase" SIZES="100"
run
check "undo: the plan is dropped" bash -c "! menu 3 | grep -q 'Undo' && [[ '$install_mode' == erase ]]"

LAYOUT=$NOW CANDIDATES=$T4 PICKS="Continue,Back,Erase" SIZES=""
run
check "back: step 2 returns to step 1" [ "$install_mode" == "erase" ]

LOCKED=$'/dev/vda3\tBitLocker\t487014\t0\tno\trefused\tBitLocker is on: in Windows, turn off Device encryption\n'
LAYOUT=$WINDISK CANDIDATES=$LOCKED PICKS="Erase" SIZES=""
run
check "refused: BitLocker is listed under Not available with the fix" grep -q '^  #3 Windows: BitLocker is on: in Windows, turn off Device encryption' "$WORK/styled"
FULL=$'/dev/vda3\tntfs\t487014\t486500\tno\tok\tWindows\n'
LAYOUT=$WINDISK CANDIDATES=$FULL PICKS="Erase" SIZES=""
run
check "refused: a partition too full to shrink is explained" grep -q '^  #3 Windows: too full to shrink; it needs 476G for its files' "$WORK/styled"

LAYOUT=$WINDISK CANDIDATES=$WIN PICKS="Shrink #3,Continue,of unallocated" SIZES="0,9999,abc,200"
run
check "size: rejects 0, too large and non-numbers, then takes 200" [ "$dualboot_free_size_mib" == "204800" ]
LAYOUT=$WINDISK CANDIDATES=$WIN PICKS="Shrink #3,Continue,of unallocated" SIZES="MAX"
run
check "size: max leaves Windows exactly what it needs" [ "$dualboot_shrink_plan" == "/dev/vda3:133120" ]

LAYOUT=$ARCHDISK CANDIDATES=$ARCH PICKS="Shrink #5,Shrink #3,Continue,end of the disk" SIZES="80,100"
run
check "several changes: shrink #5 and #3 are both planned" \
  bash -c "[[ ' $dualboot_shrink_plan ' == *' /dev/vda5:$((201932 - 81920)) '* && ' $dualboot_shrink_plan ' == *' /dev/vda3:$((285082 - 102400)) '* ]]"
check "several changes: step 2 offers both freed regions" \
  bash -c "menu 4 | grep -qx '100.0G of unallocated space between #3 and #4.*' || menu 4 | grep -q '100.0G of unallocated space between #3 and #4'"
dualboot_base_layout=$(printf '%b' "$ARCHDISK")
render_change_table true >"$WORK/table"
check "several changes: the region not chosen is left unallocated" grep -qE '^  - +100\.0G UNALLOCATED +freed from #3; left unallocated$' "$WORK/table"

LAYOUT='1\t100\t1\t/dev/vda1\tvfat\tSYSTEM\n' CANDIDATES="" PICKS="" SIZES=""
run
check "nothing to offer: no menu, straight to erase" bash -c "[[ ! -s '$WORK/menus' && '$install_mode' == erase ]]"

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
(( FAILED == 0 ))
