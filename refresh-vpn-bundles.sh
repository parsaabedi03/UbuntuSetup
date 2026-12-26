#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

if (( $# )); then
  printf 'Usage: ./refresh-vpn-bundles.sh\n' >&2
  exit 2
fi
if (( EUID == 0 )); then
  printf 'Run this updater as an ordinary user, without sudo.\n' >&2
  exit 2
fi
for tool in apt-get curl dpkg jq flock gpg sha256sum; do
  command -v "$tool" >/dev/null || { printf 'Missing command: %s\n' "$tool" >&2; exit 2; }
done
ubuntu_key=/usr/share/keyrings/ubuntu-archive-keyring.gpg
if [[ $(dpkg --print-architecture) != amd64 || ! -r $ubuntu_key ]]; then
  printf 'Use an amd64 Ubuntu system with ubuntu-keyring installed.\n' >&2
  exit 2
fi

# Keep temporary downloads and the rollback copy on the checkout filesystem.
exec 9>vpn-debs/.refresh.lock
flock -n 9 || { printf 'A VPN bundle refresh is already running.\n' >&2; exit 1; }
work=$(mktemp -d "$PWD/vpn-debs/.refresh.XXXXXXXX")
target="$PWD/vpn-debs/releases"
cleanup() {
  if [[ -d "$work/previous" && ! -e "$target" ]]; then
    mv -T -- "$work/previous" "$target" || {
      printf 'Restore the previous bundle from %s/previous\n' "$work" >&2
      return
    }
  fi
  rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

fetch() {
  curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 \
    --connect-timeout 20 --output "$2" "$1"
}

mkdir -m 0700 "$work/gnupg"
fetch https://pkg.cloudflareclient.com/pubkey.gpg "$work/cloudflare-key"
gpg --batch --homedir "$work/gnupg" --dearmor < "$work/cloudflare-key" > "$work/cloudflare.gpg"
fetch https://repo.protonvpn.com/debian/public_key.asc "$work/proton.asc"

# GitHub publishes the SHA-256 of each release asset in its release metadata.
fetch https://api.github.com/repos/Windscribe/Desktop-App/releases/latest "$work/windscribe.json"
wind_asset=$(jq -er '
  [.assets[] | select(.name | test("^windscribe_[0-9.]+_amd64\\.deb$"))]
  | if length == 1 then .[0] else error("Expected one Windscribe desktop DEB") end
  | [.name,.browser_download_url,.digest] | @tsv
' "$work/windscribe.json")
IFS=$'\t' read -r wind_name wind_url wind_digest <<< "$wind_asset"
if [[ ! $wind_url == https://github.com/Windscribe/Desktop-App/releases/download/* ||
      ! $wind_digest =~ ^sha256:[a-f0-9]{64}$ ]]; then
  printf 'Windscribe release is missing an expected URL or SHA-256 digest.\n' >&2
  exit 1
fi
fetch "$wind_url" "$work/$wind_name"
printf '%s  %s\n' "${wind_digest#sha256:}" "$work/$wind_name" | sha256sum --check --strict
[[ $(dpkg-deb -f "$work/$wind_name" Package) == windscribe ]]

# Disable host APT configuration snippets and hooks for download-only operations.
cat > "$work/apt.conf" <<'APT'
Dir::Etc::parts "-";
Dir::Etc::main "-";
APT::Architecture "amd64";
Acquire::Languages "none";
Acquire::Retries "3";
Acquire::IndexTargets::deb::DEP-11::DefaultEnabled "false";
Acquire::IndexTargets::deb::DEP-11-icons-small::DefaultEnabled "false";
Acquire::IndexTargets::deb::DEP-11-icons::DefaultEnabled "false";
Acquire::IndexTargets::deb::DEP-11-icons-hidpi::DefaultEnabled "false";
Acquire::IndexTargets::deb::CNF::DefaultEnabled "false";
APT

refresh_release() {
  local suite=$1 version=$2 apt_dir="$work/$1" release="$work/new/$1"
  local manifest uri filename bucket package
  printf '\nPreparing Ubuntu %s VPN bundle\n' "$version"
  mkdir -p "$apt_dir/lists/partial" "$apt_dir/cache/archives/partial" \
    "$release"/{cloudflare-warp,windscribe,proton-vpn-gnome-desktop,dependencies}

  fetch "https://releases.ubuntu.com/$version/" "$apt_dir/images.html"
  manifest=$(grep -oE 'ubuntu-[0-9.]+-desktop-amd64\.manifest' "$apt_dir/images.html" | sort -Vu | tail -1)
  if [[ $manifest != ubuntu-"$version"*-desktop-amd64.manifest ]]; then
    printf 'Cannot locate the Ubuntu %s desktop manifest.\n' "$version" >&2
    return 1
  fi
  fetch "https://releases.ubuntu.com/$version/$manifest" "$apt_dir/desktop.manifest"
  awk '$1 !~ /^snap:/ && NF >= 2 && $1 ~ /^[a-z0-9][a-z0-9+.:-]+$/ {
    split($1, name, ":"); arch = name[2] ? name[2] : "amd64";
    printf "Package: %s\nStatus: install ok installed\nArchitecture: %s\nVersion: %s\nDescription: desktop baseline\n\n",name[1],arch,$2
  }' "$apt_dir/desktop.manifest" > "$apt_dir/status"
  [[ -s "$apt_dir/status" ]]

  cat > "$apt_dir/sources.list" <<APT
deb [arch=amd64 signed-by=$ubuntu_key] https://archive.ubuntu.com/ubuntu $suite main universe
deb [arch=amd64 signed-by=$ubuntu_key] https://archive.ubuntu.com/ubuntu $suite-updates main universe
deb [arch=amd64 signed-by=$ubuntu_key] https://security.ubuntu.com/ubuntu $suite-security main universe
deb [arch=amd64 signed-by=$work/cloudflare.gpg] https://pkg.cloudflareclient.com/ $suite main
deb [arch=amd64 signed-by=$work/proton.asc] https://repo.protonvpn.com/debian stable main
APT
  local -a apt=(env "APT_CONFIG=$work/apt.conf" LC_ALL=C apt-get
    -o "Dir::Etc::sourcelist=$apt_dir/sources.list" -o Dir::Etc::sourceparts=-
    -o "Dir::State::lists=$apt_dir/lists" -o "Dir::State::status=$apt_dir/status"
    -o "Dir::Cache=$apt_dir/cache" -o APT::Update::Error-Mode=any)
  local -a selection=(install --download-only --no-install-recommends --no-remove -y
    cloudflare-warp proton-vpn-gnome-desktop "$work/$wind_name")
  "${apt[@]}" update
  "${apt[@]}" --print-uris "${selection[@]}" > "$apt_dir/uris"
  "${apt[@]}" "${selection[@]}"

  cp -- "$work/$wind_name" "$release/windscribe/"
  while read -r uri filename _; do
    [[ $uri == "'"* ]] || continue
    uri=${uri#\'}
    uri=${uri%\'}
    if [[ ! $filename =~ ^[a-zA-Z0-9_.+~%-]+\.deb$ ]]; then
      printf 'Unexpected APT archive name: %s\n' "$filename" >&2
      return 1
    fi
    case "$uri" in
      file:"$work/$wind_name") continue ;;
      https://pkg.cloudflareclient.com/*) bucket=cloudflare-warp ;;
      https://repo.protonvpn.com/*) bucket=proton-vpn-gnome-desktop ;;
      https://archive.ubuntu.com/*|https://security.ubuntu.com/*) bucket=dependencies ;;
      *) printf 'Unexpected package origin: %s\n' "$uri" >&2; return 1 ;;
    esac
    cp -- "$apt_dir/cache/archives/$filename" "$release/$bucket/"
  done < "$apt_dir/uris"

  for package in cloudflare-warp windscribe proton-vpn-gnome-desktop; do
    local found=false deb
    for deb in "$release/$package/"*.deb; do
      if [[ -f $deb && $(dpkg-deb -f "$deb" Package) == "$package" ]]; then
        found=true
      fi
    done
    if [[ $found != true ]]; then
      printf 'Bundle is missing %s for Ubuntu %s.\n' "$package" "$version" >&2
      return 1
    fi
  done

  for bucket in cloudflare-warp windscribe proton-vpn-gnome-desktop dependencies; do
    (
      cd "$release/$bucket"
      shopt -s nullglob
      local -a files=(*.deb)
      if (( ${#files[@]} )); then
        sha256sum -- "${files[@]}" > SHA256SUMS
      else
        : > SHA256SUMS
      fi
    )
  done
  printf 'Ubuntu Desktop %s baseline: %s\n' "$version" "$manifest" > "$release/BASELINE"
}

refresh_release noble 24.04
refresh_release resolute 26.04

if [[ -e $target ]]; then mv -T -- "$target" "$work/previous"; fi
mv -T -- "$work/new" "$target"
printf '\nRefreshed both release bundles under vpn-debs/releases/.\n'
printf 'Review the changed DEBs and manifests before committing them to Git.\n'
