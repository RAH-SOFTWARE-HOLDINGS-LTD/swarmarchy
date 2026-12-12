#!/bin/bash
# Tests the configurator's "make room" menu: how swarmarchy-drive-shrink's candidates become
# menu entries, and what a choice sets for user_dualboot.env. Loads the real functions from
# the configurator, with gum and the helper stubbed. No root, loop devices or disks needed.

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

{
  sed -n -e '/^MIN_DUALBOOT_MIB=/p' -e '/^DUALBOOT_ESP_MIB=/p' -e '/^ESP_TYPE_GUID=/p' "$CONFIGURATOR"
  for fn in install_mode_form swarm_size_form; do
    sed -n "/^${fn}() {/,/^}/p" "$CONFIGURATOR"
  done
} >"$WORK/functions.sh"
# shellcheck source=/dev/null
source "$WORK/functions.sh"

# Stubs. CANDIDATES is the helper's output, FREE the largest free region, PICK a substring of
# the menu entry to choose, SIZES the comma-separated answers to the size prompt, in order.
step() { :; }
notice() { :; }
abort() { echo "ABORT" >&2; exit 1; }
find_previous_swarmarchy() { :; }
find_existing_esp() { echo /dev/vda1; }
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
      head -1 "$WORK/sizes"
      sed -i 1d "$WORK/sizes"
      ;;
    style) shift; while [[ $1 == --* ]]; do shift 2; done; echo "$*" >>"$WORK/styled" ;;
  esac
}

# A 476 GiB Windows partition (keeps 130 GiB), a refused BitLocker one, an 80 GiB ext4.
WIN=$'/dev/vda3\tntfs\t487424\t133120\tno\tok\tWindows\n'
LOCKED=$'/dev/vda4\tBitLocker\t102400\t0\tno\trefused\tBitLocker is on: in Windows, turn off Device encryption\n'
EXT=$'/dev/vda5\text4\t81920\t2048\tyes\tok\tLinux (ext4)\n'
disk=/dev/vda

run() { : >"$WORK/styled"; tr ',' '\n' <<<"$SIZES" >"$WORK/sizes"; install_mode_form; }

CANDIDATES="$WIN$LOCKED$EXT" FREE="" PICK="shrink /dev/vda3" SIZES="150,"
run
check "menu offers shrinking Windows" grep -q 'Make room: shrink /dev/vda3 (Windows, 476G, must keep 130G)' "$WORK/menu"
check "menu offers deleting ext4" grep -q 'Make room: delete /dev/vda5 (Linux (ext4), 80G) and install there' "$WORK/menu"
check "menu does not offer deleting Windows" bash -c "! grep -q 'delete /dev/vda3' '$WORK/menu'"
check "menu still offers erasing the disk" grep -q 'Erase the whole disk' "$WORK/menu"
check "BitLocker partition is explained, not offered" grep -q 'vda4.*Device encryption' "$WORK/styled"
check "shrink: mode is dualboot" [ "$install_mode" == "dualboot" ]
check "shrink: action is shrink" [ "$dualboot_action" == "shrink" ]
check "shrink: Swarmarchy gets 150 GiB" [ "$dualboot_free_size_mib" == "153600" ]
check "shrink: Windows partition becomes 326 GiB" [ "$dualboot_shrink_new_mib" == "333824" ]
check "shrink: partition recorded" [ "$dualboot_shrink_part" == "/dev/vda3" ]

CANDIDATES="$WIN" FREE="" PICK="shrink /dev/vda3" SIZES="10,9999,abc,200,"
run
check "size prompt rejects too small, too large and non-numbers, then takes 200" [ "$dualboot_free_size_mib" == "204800" ]

CANDIDATES="$WIN$EXT" FREE="" PICK="delete /dev/vda5" SIZES="200,50,"
run
check "delete: action and partition recorded" [ "$dualboot_action:$dualboot_delete_part" == "delete:/dev/vda5" ]
check "delete: size prompt caps at the partition (rejects 200 of 80 GiB), takes 50" [ "$dualboot_free_size_mib" == "51200" ]
check "delete: partition's full size kept for the confirmation screen" [ "$dualboot_delete_old_mib" == "81920" ]

CANDIDATES="$WIN" FREE="477000 490000 13000" PICK="Erase" SIZES=""
run
check "erase stays a whole-disk install" [ "$install_mode" == "erase" ]
check "13 GiB of free space alone is not offered" bash -c "! grep -q 'free space' '$WORK/menu'"

CANDIDATES=$'/dev/vda3\tntfs\t40960\t30720\tno\tok\tWindows\n' FREE="" PICK="Erase" SIZES=""
run
check "a partition that cannot spare 21 GiB is explained, not offered" \
  bash -c "! grep -q 'shrink' '$WORK/menu' && grep -q 'too full' '$WORK/styled'"

CANDIDATES="" FREE="" PICK="" SIZES=""
rm -f "$WORK/menu"
run
check "nothing to offer: no menu, straight to erase" bash -c "[[ ! -e '$WORK/menu' && '$install_mode' == erase ]]"

printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
(( FAILED == 0 ))
