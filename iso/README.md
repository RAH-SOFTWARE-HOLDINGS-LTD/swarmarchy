# Swarmarchy ISO

The Swarmarchy ISO installs Swarmarchy on Snapdragon X laptops (aarch64). It includes the
Swarmarchy Configurator as a front-end to archinstall, and runs the layer's `install.sh` (the
repository root) once base Arch is set up. Flashing and running it:
[`docs/06-custom-iso.md`](../docs/06-custom-iso.md).

## Building the ISO in GitHub Actions

Three workflows. The ISO bundles the Qualcomm board firmware and AUR packages (`brave-bin`,
`obsidian-appimage`) that must not be published, so 1 and 3 are templates in `github-workflows/`
for a **private** repository; they never run in this public one.

| # | Workflow | Repository | Release |
|---|---|---|---|
| 1 | Build brave + obsidian (`private-packages.yml`) | private | `brave-obsidian-YYYY.MM` |
| 2 | Publish packages (`.github/workflows/packages.yml`) | this one | `swarmarchy-packages-YYYY.MM` |
| 3 | Build private ISO (`build-iso.yml`) | private | `iso-YYYY.MM` |

- **When:** 1 March, July and November. 1 and 2 build the newest versions; 3 builds the ISO from
  that month's 1 and 2 plus today's Arch Linux ARM kernel and firmware, and tests that it installs.
  Passed: 3 saves everything it was built from as `iso-YYYY.MM`, and the ISO is downloadable from
  the run page for 1 day.
- **Failed:** each retries on the 8th, 15th, 22nd and 29th until that month's release exists.
  If the whole month fails, nothing more happens until the next cycle.
- **By hand:** any of them, as often as needed. Releases are named `…-YYYY.MM-manual`; a second
  one in the same month replaces it. Runs with `from` set create no release.
- **Kept:** every release is deleted once older than `MAX_AGE_DAYS` (364, i.e. 1 year: the last 3
  scheduled ones), judged by the month in its name, so a month's releases expire together.
  How to set it is explained next to `MAX_AGE_DAYS` in each workflow; change it in all three when
  the schedule changes.
- **`iso-YYYY.MM` holds:** `kernel.tar`, `firmware.tar.gz` and `SOURCE.txt` (the swarmarchy
  commit and the two package releases used). Not the ISO (over GitHub's 2 GiB file limit) and
  not copies of the packages: a rebuild downloads those from releases 1 and 2.

Setup: copy `private-packages.yml` and `build-iso.yml` to the private repository's
`.github/workflows/`, and put the board firmware in its `firmware/` folder, e.g.
`firmware/x1e80100/LENOVO/83ED/*.mbn`.

### When the ISO build fails

1. Open the failed run of **Build private ISO (aarch64)** and see which step failed.
2. If a package is the cause (e.g. walker): wait for a fixed version in the AUR, then run
   **Publish packages (aarch64)** in this repository by hand (or **Build brave + obsidian** in
   the private one for brave/obsidian). That makes `…-YYYY.MM-manual`.
3. Run **Build private ISO (aarch64)** by hand with `from` empty. It uses the newest releases
   (the manual one you just made). Repeat 2-3 until it passes; it saves `iso-YYYY.MM-manual`.

### Getting an ISO

- **Newest:** run **Build private ISO (aarch64)** with `from` empty. Download the `.iso` from the
  run page (Artifacts) within 1 day.
- **A saved one, e.g. March 2027:** run it with `from` = `2027.03` (or `2027.06-manual`). It
  rebuilds that ISO from `iso-2027.03` and the package releases it names: the same packages,
  kernel, firmware and swarmarchy commit; Arch Linux ARM's other packages are today's. Download
  it from the run page. The `iso-*` entries under Releases are the months you can rebuild.

## Building the ISO locally (backup)

`bin/swarmarchy-iso-make` builds the same private ISO into `release/` when Actions is not
available. It needs `SWARMARCHY_FIRMWARE_DIR` (the board firmware folder) and
`SWARMARCHY_PRIVATE_REPO` (the private repository with the `brave-obsidian-*` releases, read with
`gh`); `--local-source` installs the layer from this checkout instead of cloning it. The result
must stay private.

## Install-failure log upload

When an install fails, the failure menu offers "Upload log for support", which pastes the log
to [dpaste.org](https://dpaste.org) and prints a URL you can open on another computer. No
account, token or infrastructure is needed, and nothing is required to build the ISO. The log
is truncated to its last 200 KiB and the paste expires after a week. See
`swarmarchy-upload-file` in the installer repo.
