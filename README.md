# Swarmarchy ISO

The Swarmarchy ISO streamlines [the installation of Swarmarchy](https://learn.omacom.io/2/the-swarmarchy-manual/50/getting-started). It includes the Swarmarchy Configurator as a front-end to archinstall and automatically launches the [Swarmarchy Installer](https://github.com/basecamp/omarchy) after base arch has been setup.

## Downloading the latest ISO

See the ISO link on [omarchy.org](https://omarchy.org).

## Creating the ISO

Run `./bin/swarmarchy-iso-make` and the output goes into `./release`. You can build from your local $SWARMARCHY_PATH for testing by using `--local-source` or from a checkout of the dev branch (instead of master) by using `--dev`.

### Environment Variables

You can customize the repositories used during the build process by passing in variables:

- `SWARMARCHY_INSTALLER_REPO` - GitHub repository for the installer (default: `basecamp/omarchy`)
- `SWARMARCHY_INSTALLER_REF` - Git ref (branch/tag) for the installer (default: `master`)

Example usage:
```bash
SWARMARCHY_INSTALLER_REPO="myuser/swarmarchy-fork" SWARMARCHY_INSTALLER_REF="some-feature" ./bin/swarmarchy-iso-make
```

## Building the ISO in GitHub Actions

The workflows are templates in `github-workflows/`, not in `.github/workflows`, so they never
run in this public repository: the ISO bundles the Qualcomm board firmware and AUR packages
(`brave-bin`, `obsidian-appimage`) that must not be published.

1. In a **private** repository, copy both templates (`build-iso.yml`, `private-packages.yml`)
   to `.github/workflows/`.
2. Put the board firmware in that repository's `firmware/` folder, e.g.
   `firmware/x1e80100/LENOVO/83ED/*.mbn`.
3. Run **Build private packages (aarch64)** once; it then rebuilds monthly into the
   repository's private release `private-packages`.
4. Run **Build private ISO (aarch64)**. The `.iso` and its `.sha256` download from the run page
   for 1 day.

## Testing the ISO

Run `./bin/swarmarchy-iso-boot [release/swarmarchy.iso]`.

## Install-failure log upload

When an install fails, the failure menu offers "Upload log for support", which pastes the log
to [dpaste.org](https://dpaste.org) and prints a URL you can open on another computer. No
account, token or infrastructure is needed, and nothing is required to build the ISO. The log
is truncated to its last 200 KiB and the paste expires after a week. See
`swarmarchy-upload-file` in the installer repo.
