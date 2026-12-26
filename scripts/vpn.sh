install_bundled_vpn() {
  local package=$1 bundle="vpn-debs/$1" file found=false
  local -a installers=()
  if installed "$package"; then return 0; fi
  if [[ ! -r "$bundle/SHA256SUMS" ]]; then
    printf 'Missing VPN installer bundle: %s\n' "$bundle" >&2
    return 1
  fi
  (cd "$bundle" && sha256sum --check --strict SHA256SUMS) || return 1
  while read -r _ file; do
    if [[ ! $file =~ ^[a-zA-Z0-9_.+%-]+\.deb$ ]]; then return 1; fi
    if [[ $(dpkg-deb -f "$bundle/$file" Package) == "$package" ]]; then found=true; fi
    installers+=("./$bundle/$file")
  done < "$bundle/SHA256SUMS"
  if [[ $found != true ]]; then return 1; fi

  # Try the checked-in packages and local cache before consulting Ubuntu mirrors.
  apt_install --no-download "${installers[@]}" && return 0
  apt_install "${installers[@]}" && return 0
  sudo apt-get update && apt_install "${installers[@]}"
}
