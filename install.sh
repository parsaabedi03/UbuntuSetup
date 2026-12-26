#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

read_list() {
  awk 'NF && $1 !~ /^#/' "$1"
}

if (( $# > 1 )); then
  echo 'Usage: ./install.sh [--plan|--apply|--vpn-only|--continue]' >&2
  exit 2
fi
case "${1:---plan}" in
  --plan)
    for manifest in vpn volta apt vendor-apt deb-downloads snap pipx flatpak appimages node-tools; do
      printf '\n[%s]\n' "$manifest"
      read_list "packages/$manifest.txt"
    done
    printf '\nAdditional installers: Docker Engine, MongoDB Community, PostgreSQL, Neovim, XAMPP, hide.me, Xray, Neofetch or Fastfetch.\n'
    exit 0
    ;;
  --apply|--vpn-only|--continue) ;;
  *) echo 'Usage: ./install.sh [--plan|--apply|--vpn-only|--continue]' >&2; exit 2 ;;
esac

source /etc/os-release
arch=$(dpkg --print-architecture)
codename=${VERSION_CODENAME:-}
if [[ ${ID:-} != ubuntu || $arch != amd64 || ! $codename =~ ^[a-z][a-z0-9-]*$ ]] ||
   ! dpkg --compare-versions "${VERSION_ID:-0}" ge 24.04; then
  echo 'Ubuntu 24.04 or newer on amd64 is required.' >&2
  exit 2
fi
if (( EUID == 0 )); then
  echo 'Run as your normal desktop user. The script invokes sudo for system changes.' >&2
  exit 2
fi

source scripts/apt.sh
source scripts/downloads.sh
source scripts/vpn.sh
source scripts/report.sh
export PATH="$HOME/.local/bin:$PATH"
failures=()
results=()
scratch=$(mktemp -d)
log_dir="${XDG_STATE_HOME:-$HOME/.local/state}/ubuntu-setup"
mkdir -p "$log_dir"
run_log=$(mktemp "$log_dir/run.XXXXXXXX.log")
trap 'print_report; rm -rf -- "$scratch"' EXIT
show_download_progress=false
if [[ -t 1 ]]; then show_download_progress=true; fi
stage_number=0
mapfile -t vpn_packages < <(read_list packages/vpn.txt)
stage_total=${#vpn_packages[@]}
if [[ $1 != --vpn-only ]]; then (( stage_total += 11 )); fi

sudo -v
for package in "${vpn_packages[@]}"; do
  show_stage "Offline VPN: $package"
  run_step "Bundled VPN: $package" install_bundled_vpn "$package"
done

if [[ $1 == --vpn-only ]]; then
  if (( ${#failures[@]} )); then exit 1; fi
  exit 0
fi
if [[ $1 == --apply ]]; then
  printf '\nConnect your preferred VPN, then press Enter to continue. Type q to stop.\n'
  if [[ ! -t 0 ]] || ! read -r reply || [[ -n $reply ]]; then
    printf 'Workstation installation paused. Run ./install.sh --continue when ready.\n'
    if (( ${#failures[@]} )); then exit 1; fi
    exit 0
  fi
fi
show_stage "Installer prerequisites"
run_step 'Initial APT index refresh' apt_with_progress update
failed_before_prerequisites=${#failures[@]}
run_step 'Installer prerequisites' install_missing_apt ca-certificates curl file jq snapd unzip
if (( ${#failures[@]} > failed_before_prerequisites )); then exit 1; fi
show_stage "Volta and the Node.js toolchain"
setup_volta || exit 1
show_stage "APT repositories"
install_vendor_sources
run_step 'APT index refresh with vendor repositories' apt_with_progress -o APT::Update::Error-Mode=any update
show_stage "APT packages"
install_package_list packages/apt.txt
install_package_list packages/vendor-apt.txt
show_stage "Docker, databases, and system information"
run_step 'Docker Engine and Compose' install_docker
run_step 'MongoDB Community 8.0' install_mongodb
run_step 'PostgreSQL' install_postgresql
run_step 'Neofetch or Fastfetch' install_system_info

show_stage "Vendor DEB installers"
while read -r package url; do
  run_step "Vendor installer: $package" install_deb "$package" "$url"
done < <(read_list packages/deb-downloads.txt)

show_stage "Snap applications"
while read -r app channel; do
  if ! snap list "$app" >/dev/null 2>&1; then
    run_step "Snap: $app" sudo snap install "$app" --channel="$channel"
  else
    record_status "ALREADY INSTALLED" "Snap: $app"
  fi
done < <(read_list packages/snap.txt)

show_stage "pipx and Flatpak applications"
while read -r app; do
  if ! pipx list --json | jq -e --arg app "$app" '.venvs | has($app)' >/dev/null; then
    run_step "pipx: $app" pipx install "$app"
  else
    record_status "ALREADY INSTALLED" "pipx: $app"
  fi
done < <(read_list packages/pipx.txt)

if [[ -n $(read_list packages/flatpak.txt) ]]; then
  run_step 'Flatpak: Flathub' flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
  while read -r remote app; do
    if ! flatpak info --user "$app" >/dev/null 2>&1 && ! flatpak info --system "$app" >/dev/null 2>&1; then
      run_step "Flatpak: $app" flatpak install --user --noninteractive "$remote" "$app"
    else
      record_status "ALREADY INSTALLED" "Flatpak: $app"
    fi
  done < <(read_list packages/flatpak.txt)
fi

show_stage "AppImages"
while read -r command label url; do
  run_step "AppImage: $command" install_appimage "$command" "$label" "$url"
done < <(read_list packages/appimages.txt)

show_stage "Additional Node tools"
setup_node_tools
show_stage "Standalone applications"
run_step 'Neovim' install_neovim
run_step 'XAMPP' install_xampp
run_step 'hide.me' install_hideme
run_step 'Xray' install_xray

if (( ${#failures[@]} )); then
  exit 1
fi
echo 'Installation finished. See README.md for first-run steps.'
