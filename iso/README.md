# Swarmarchy ISO

The Swarmarchy ISO installs Swarmarchy on Snapdragon X laptops (aarch64). It includes the
Swarmarchy Configurator as a front-end to archinstall, and runs the layer's `install.sh` (the
repository root) once base Arch is set up. Flashing and running it:
[`docs/06-custom-iso.md`](../docs/06-custom-iso.md).

## Building the ISO in GitHub Actions

The workflows are templates in `github-workflows/`, not in `.github/workflows`, so they never
run in this public repository: the ISO bundles the Qualcomm board firmware and AUR packages
(`brave-bin`, `obsidian-appimage`) that must not be published.

1. In a **private** repository, copy the three templates (`build-iso.yml`, `private-packages.yml`,
   `private-packages-update.yml`) to `.github/workflows/`.
2. Put the board firmware in that repository's `firmware/` folder, e.g.
   `firmware/x1e80100/LENOVO/83ED/*.mbn`.
3. Add `.github/private-packages.txt`, pinning `brave-bin` and `obsidian-appimage` to AUR commits in
   the format of `packages/aur.txt`.
4. In the repository's Settings > Actions > General, allow GitHub Actions to create pull requests
   (the 4-monthly update opens one).
5. Run **Build private packages (aarch64)** once. After that, **Try private package updates** runs
   on 1 January, May and September, tests the newest versions and opens a pull request; merging a
   scheduled one publishes a dated set `private-packages-YYYY.MM` (the last 3 are kept).
6. Run **Build private ISO (aarch64)**. `package_set` picks the current packages or a dated set
   (`YYYY.MM`) to rebuild an older ISO with that set's packages, kernel and swarmarchy commit. The
   `.iso` and its `.sha256` download from the run page for 1 day.

## Building the ISO locally (backup)

`bin/swarmarchy-iso-make` builds the same private ISO into `release/` when Actions is not
available. It needs `SWARMARCHY_FIRMWARE_DIR` (the board firmware folder) and
`SWARMARCHY_PRIVATE_REPO` (the private repository with the `private-packages` release, read with
`gh`); `--local-source` installs the layer from this checkout instead of cloning it. The result
must stay private.

## Install-failure log upload

When an install fails, the failure menu offers "Upload log for support", which pastes the log
to [dpaste.org](https://dpaste.org) and prints a URL you can open on another computer. No
account, token or infrastructure is needed, and nothing is required to build the ISO. The log
is truncated to its last 200 KiB and the paste expires after a week. See
`swarmarchy-upload-file` in the installer repo.
