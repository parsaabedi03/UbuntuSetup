#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

read_list() {
  awk 'NF && $1 !~ /^#/' "$1"
}

if (( $# > 1 )); then
  echo 'Usage: ./install.sh [--plan|--apply|--vpn-only]' >&2
  exit 2
fi
case "${1:---plan}" in
  --plan)
    for manifest in vpn apt vendor-apt deb-downloads snap pipx flatpak appimages volta; do
      printf '\n[%s]\n' "$manifest"
      read_list "packages/$manifest.txt"
    done
    printf '\nAdditional installers: Docker Engine, MongoDB Community, PostgreSQL, Neovim, XAMPP, hide.me, Xray, Neofetch or Fastfetch.\n'
    exit 0
    ;;
  --apply|--vpn-only) ;;
  *) echo 'Usage: ./install.sh [--plan|--apply|--vpn-only]' >&2; exit 2 ;;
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
export PATH="$HOME/.local/bin:$PATH"
failures=()
run_step() {
  local label=$1
  shift
  printf '\n== %s ==\n' "$label"
  if ! "$@"; then failures+=("$label"); fi
}

scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
sudo -v
while read -r package; do
  run_step "Bundled VPN: $package" install_bundled_vpn "$package"
done < <(read_list packages/vpn.txt)

if [[ $1 == --vpn-only ]]; then
  if (( ${#failures[@]} )); then
    printf 'VPN installation failed: %s\n' "${failures[@]}" >&2
    exit 1
  fi
  exit 0
fi
run_step 'Initial APT index refresh' sudo apt-get update
install_missing_apt ca-certificates curl file jq snapd unzip
install_vendor_sources
run_step 'APT index refresh with vendor repositories' sudo apt-get -o APT::Update::Error-Mode=any update
install_package_list packages/apt.txt
install_package_list packages/vendor-apt.txt
run_step 'Docker Engine and Compose' install_docker
run_step 'MongoDB Community 8.0' install_mongodb
run_step 'PostgreSQL' install_postgresql
run_step 'Neofetch or Fastfetch' install_system_info

while read -r package url; do
  run_step "Vendor installer: $package" install_deb "$package" "$url"
done < <(read_list packages/deb-downloads.txt)

while read -r app channel; do
  if ! snap list "$app" >/dev/null 2>&1; then
    run_step "Snap: $app" sudo snap install "$app" --channel="$channel"
  fi
done < <(read_list packages/snap.txt)

while read -r app; do
  if ! pipx list --json | jq -e --arg app "$app" '.venvs | has($app)' >/dev/null; then
    run_step "pipx: $app" pipx install "$app"
  fi
done < <(read_list packages/pipx.txt)

if [[ -n $(read_list packages/flatpak.txt) ]]; then
  run_step 'Flatpak: Flathub' flatpak remote-add --user --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
  while read -r remote app; do
    if ! flatpak info --user "$app" >/dev/null 2>&1 && ! flatpak info --system "$app" >/dev/null 2>&1; then
      run_step "Flatpak: $app" flatpak install --user --noninteractive "$remote" "$app"
    fi
  done < <(read_list packages/flatpak.txt)
fi

while read -r command label url; do
  run_step "AppImage: $command" install_appimage "$command" "$label" "$url"
done < <(read_list packages/appimages.txt)

run_step 'Volta' setup_volta
run_step 'Neovim' install_neovim
run_step 'XAMPP' install_xampp
run_step 'hide.me' install_hideme
run_step 'Xray' install_xray

if (( ${#failures[@]} )); then
  printf '\nPending or failed steps:\n' >&2
  printf '  %s\n' "${failures[@]}" >&2
  exit 1
fi
echo 'Installation finished. See README.md for first-run steps.'
