# UbuntuSetup

Rebuilds the Ubuntu desktop software inventory on Ubuntu 24.04 or newer, on amd64. It uses the current Ubuntu codename for release-specific repositories. Ubuntu 24.04 LTS and 26.04 LTS are the primary targets. The full desktop requires a supported Ubuntu release and compatible packages from each vendor.

## Install on a fresh Ubuntu desktop

```bash
sudo apt update
sudo apt install -y git
git clone git@github.com:parsaabedi03/UbuntuSetup.git
cd UbuntuSetup
./install.sh --apply
```

SSH cloning uses a GitHub SSH key with access to the repository. Use `./install.sh --plan` to review the manifests without changing the machine. Run the installer as your normal desktop user. It calls `sudo` for system changes and downloads packages and installers during the run.

## Install the VPNs first

The full setup installs Cloudflare WARP, Windscribe, and Proton VPN in that order, then pauses. Connect the VPN you prefer and press Enter to install the rest. Type `q` to stop at the pause, or run `./install.sh --vpn-only` to stop automatically after the VPN stage. Run `./install.sh --continue` when you are connected and ready to proceed. In noninteractive sessions, `--apply` stops at the pause automatically.

The VPN stage uses the verified DEBs in `vpn-debs/` and runs APT with downloads disabled. Ubuntu dependency bundles are selected by release codename and are intended for standard amd64 Ubuntu Desktop installations. A custom or older package baseline may require additional Ubuntu dependencies. If a release has no local bundle, the script reports the missing manifest. Other workstation applications still use their usual online sources.

Each run prints a summary marking applications as installed, already installed, or failed. The summary includes the error exit code and the last diagnostic line for failures. Full logs are stored in `${XDG_STATE_HOME:-$HOME/.local/state}/ubuntu-setup/`. Rerunning skips installed programs, and the script tries each application even when an earlier application fails.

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
