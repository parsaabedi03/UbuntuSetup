# UbuntuSetup

Rebuilds the Ubuntu desktop software inventory on Ubuntu 24.04 or newer, on amd64. It uses the current Ubuntu codename for release-specific repositories. Ubuntu 24.04 LTS and 26.04 LTS are the primary targets. The full desktop requires a supported Ubuntu release and compatible packages from each vendor.

## Install on a fresh Ubuntu desktop

Use a normal desktop account with sudo access. The offline VPN bundles are
prepared for Ubuntu Desktop 24.04 LTS and 26.04 LTS on amd64.

### 1. Get the project

You can download and extract the [current GitHub ZIP](https://github.com/parsaabedi03/UbuntuSetup/archive/refs/heads/main.zip).
Open a terminal in the extracted directory. This route works without Git and
lets you transfer the ZIP to the target machine before setup.

If you prefer to clone, install Git and use an SSH key that has access to the
repository.

```bash
sudo apt update
sudo apt install -y git
git clone git@github.com:parsaabedi03/UbuntuSetup.git
cd UbuntuSetup
```

### 2. Preview the installation

```bash
./install.sh --plan
```

This prints the package manifests and leaves the machine untouched. APT handles
the dependency order within each package group.

### 3. Install the VPNs

```bash
./install.sh --apply
```

The script asks for sudo access and attempts the VPNs in this order.

1. Cloudflare WARP
2. Windscribe
3. Proton VPN Desktop and its bundled CLI

It uses local DEBs and the matching Ubuntu dependency bundle in `vpn-debs/`,
with network APT sources disabled for this stage. If a package is missing or the
machine has a different package baseline, the log records the failure. If
another APT process holds the installation lock, the installer waits up to two
minutes per attempt. If it times out, let the other package operation finish
and rerun the installer.

To install just the VPNs and exit at the end of this stage, use
`./install.sh --vpn-only` instead.

### 4. Connect a VPN and continue

When the script pauses, use a second terminal or the desktop to open and
connect one VPN. Once the connection is ready, return to the installer and
press **Enter**.

If you typed `q`, used `--vpn-only`, or ran `--apply` without an interactive
terminal, connect a VPN and resume with:

```bash
./install.sh --continue
```

The resume command checks the VPN stage again and skips VPNs that are already
installed.

### 5. Let the installer finish

The script refreshes Ubuntu's APT indexes and installs any missing installer
prerequisites. It then sets up the development runtime in this order.

1. Volta
2. Node.js `26.15.1` through Volta
3. npm `12.2.3` through Volta
4. pnpm `11.25.0` through Volta

The runtime phase needs internet access. Once it succeeds, setup continues with
the remaining APT packages, Docker and databases, vendor DEBs, Snaps, any
configured pipx and Flatpak apps, AppImages, and the remaining command-line
tools. If the runtime phase fails, the installer stops and prints the error.

### 6. Follow progress and review the report

While setup runs, it prints the current stage number and streams APT output to
the terminal and the log. APT labels download and installation progress
separately, with percentages for its current batch. Direct DEB and AppImage
steps announce the download and installation separately. In an interactive
terminal, the direct-download bar shows the progress of the current file
when the server provides its size. Each step reports its outcome when it finishes. The stage counter tracks groups of
work and can advance even when a group has nothing to install.

The summary shows what was installed, what was already present, and what failed.
The full log path is printed at exit. Logs are stored under
`${XDG_STATE_HOME:-$HOME/.local/state}/ubuntu-setup/`. After fixing any failure,
rerun `./install.sh --continue`. Open a new terminal to pick up Volta and the
pnpm shell setting.

## What it installs

The manifests omit desktop defaults such as Firefox, App Center, Firmware Updater, and Snap Desktop Integration. The installer checks for its own command-line prerequisites and adds only the missing ones.

- **Development and databases** — Docker Engine, Buildx, Compose, Docker Desktop, MongoDB Community 8.0, MongoDB Compass, PostgreSQL, Apache, PHP, MySQL, XAMPP, Neovim, Volta, and the optional Node tools in the manifest. After the VPN pause and installer prerequisites, Volta installs Node.js, npm, and pnpm in the order recorded in `packages/volta.txt`. The remaining installs start after those steps succeed. The setup enables Volta’s pnpm feature in the current shell and persists it in Bash startup and any existing or active Zsh startup file.
- **Desktop software** — Brave, Chrome, VS Code, Cursor, ChatGPT, Claude Desktop, Navicat Premium 16, and the Snap applications in the manifest.
- **Networking tools** — Cloudflare WARP, cloudflared, ngrok, Proton VPN, Windscribe, hide.me, WireGuard, Xray, and v2rayN.

APT uses signed repositories with scoped keys. The installer downloads vendor DEBs and AppImages automatically. Navicat still requires an active license. Docker Desktop may need KVM access and first-launch license acceptance. VPN clients and cloud tools may require sign-in, enrollment, or tokens. Check the vendor requirements for [Docker Desktop](https://docs.docker.com/desktop/setup/install/linux/ubuntu/) on the target hardware.

### Distribution differences

- **Docker Engine** uses Docker's repository when it publishes packages for the target release. Otherwise the script tries Ubuntu's Docker, Buildx, and Compose packages. Docker Desktop uses the vendor DEB. [Docker Engine documentation](https://docs.docker.com/engine/install/ubuntu/)
- **MongoDB** uses the native 8.0 packages when available. The fallback is a MongoDB Community 8.0 container on the system Docker engine with a persistent named volume and a port bound to `127.0.0.1:27017`. This fallback is intended for local development. [MongoDB platform support](https://www.mongodb.com/docs/community-platform-support/) · [MongoDB Docker documentation](https://www.mongodb.com/docs/manual/administration/install-community-docker/)
- **PostgreSQL** prefers version 18 through PGDG and uses the Ubuntu package if version 18 is unavailable. [PostgreSQL Ubuntu downloads](https://www.postgresql.org/download/linux/ubuntu/)
- The installer reports unavailable packages and failed steps, exits with a nonzero status if any remain, and can be rerun after resolving the cause. Restart your shell to pick up Volta and the user executable directory.
- Reruns skip installed APT and DEB packages, Snap and Flatpak apps, pipx apps, and matching Node tool versions. Existing Docker installations receive only missing components. The script leaves an existing PostgreSQL server or MongoDB container in place.

XAMPP and the system Apache/MySQL packages are installed side by side. Start the XAMPP stack only when the ports it needs are available. Application data, VPN profiles, browser sessions, private keys, and the machine-specific scripts found on the source system should be restored separately from your own backup.

## Refresh the offline VPN bundles

Run `./refresh-vpn-bundles.sh` on an amd64 Ubuntu system with internet access. It
downloads updated installers and rebuilds the 24.04 and 26.04 dependency bundles.
See [the bundle guide](vpn-debs/README.md#refresh-the-offline-bundles) for
prerequisites and the files to review before committing the refresh.

## Update the inventory

`packages/apt-inventory.txt` records the original 133 manually marked APT packages for reference. Edit `packages/apt.txt` to change what gets restored. The other files in `packages/` list vendor packages, DEB download URLs, AppImages, Snaps, Flatpaks, pipx apps, Volta runtime versions, and Node tools. Release-specific repository definitions are in `scripts/apt.sh` and `apt/sources/`.

```bash
apt-mark showmanual > packages/apt-inventory.txt
git add packages
git commit -m "Update workstation package manifest"
git push
```
