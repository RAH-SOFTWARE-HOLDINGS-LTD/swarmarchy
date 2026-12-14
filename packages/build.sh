#!/bin/bash

# Build the [swarmarchy] package repo: every AUR name in packages/aur.txt plus every
# packages/<name>/PKGBUILD, then a pacman database over the result.
#
# Runs as root inside an Arch Linux ARM container (menci/archlinuxarm), as
# .github/workflows/packages.yml does:
#   packages/build.sh <packages dir> <output dir> [aur list file]
# makepkg refuses to run as root, so the builds run as a throwaway user.
#
# AUR_LATEST=1 ignores the pinned commits and builds each package at the AUR's newest commit
# (the 4-monthly update candidate, .github/workflows/packages-update.yml). VERSIONS_FILE, when
# set, receives one line per AUR package: "<name> <commit>  # <version>", the format of aur.txt.

set -euo pipefail

packages_dir=$1
out=$2
aur_list=${3:-$packages_dir/aur.txt}

# pacman's download sandbox needs Landlock, which some kernels lack.
grep -q '^DisableSandbox' /etc/pacman.conf ||
  sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
pacman-key --init
pacman-key --populate archlinuxarm
pacman -Syu --noconfirm --needed base-devel git sudo

id builder &>/dev/null || useradd -m builder
echo "builder ALL=(ALL) NOPASSWD: ALL" >/etc/sudoers.d/builder
mkdir -p "$out"
chown builder "$out"

build() { # <source dir>
  local dir=$1 arch_flag=()
  # Some AUR recipes list only x86_64 although they build fine on aarch64 (tzupdate).
  if ! (source "$dir/PKGBUILD" && [[ " ${arch[*]} " == *" aarch64 "* || " ${arch[*]} " == *" any "* ]]); then
    arch_flag=(--ignorearch)
  fi
  (cd "$dir" && sudo -u builder env PKGDEST="$out" makepkg -s --noconfirm "${arch_flag[@]}")
}

# Each line is "<name> <AUR commit>" (see aur.txt): build that exact commit, so the published
# versions only change when aur.txt does. A line without a commit builds the AUR's latest.
[[ -n ${VERSIONS_FILE:-} ]] && : >"$VERSIONS_FILE"
while read -r pkg commit _; do
  [[ -z $pkg || $pkg == \#* ]] && continue
  dir="/home/builder/$pkg"
  if [[ ${AUR_LATEST:-0} != "1" && -n $commit && $commit != \#* ]]; then
    sudo -u builder git clone -q "https://aur.archlinux.org/$pkg.git" "$dir"
    sudo -u builder git -C "$dir" checkout -q "$commit"
  else
    [[ ${AUR_LATEST:-0} == "1" ]] ||
      echo "warning: $pkg is not pinned in $(basename "$aur_list"); building the AUR's latest" >&2
    sudo -u builder git clone -q --depth 1 "https://aur.archlinux.org/$pkg.git" "$dir"
  fi
  if [[ -n ${VERSIONS_FILE:-} ]]; then
    printf '%-30s %s  # %s\n' "$pkg" "$(git -C "$dir" rev-parse HEAD)" \
      "$(awk -F' = ' '/^\tepoch/ {e = $2 ":"} /^\tpkgver/ {v = $2} /^\tpkgrel/ {r = $2} END {print e v "-" r}' "$dir/.SRCINFO")" \
      >>"$VERSIONS_FILE"
  fi
  build "$dir"
done <"$aur_list"

for recipe in "$packages_dir"/*/PKGBUILD; do
  [[ -f $recipe ]] || continue # no recipes of our own (the private package build)
  name=$(basename "$(dirname "$recipe")")
  cp -r "$(dirname "$recipe")" "/home/builder/$name"
  chown -R builder "/home/builder/$name"
  build "/home/builder/$name"
done

# repo-add makes swarmarchy.db and swarmarchy.files symlinks; a release asset cannot be a
# symlink, so replace them with copies of the archives they point at.
cd "$out"
repo-add swarmarchy.db.tar.gz ./*.pkg.tar.*
for link in swarmarchy.db swarmarchy.files; do
  cp --remove-destination "$(readlink "$link")" "$link"
done
ls -l
