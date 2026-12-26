vpn_collect_debs() {
  local bundle=$1 file name version current
  [[ -r "$bundle/SHA256SUMS" ]] || {
    printf 'Missing offline bundle manifest: %s/SHA256SUMS\n' "$bundle" >&2
    return 1
  }
  if [[ ! -s "$bundle/SHA256SUMS" ]]; then return 0; fi
  (cd "$bundle" && sha256sum --check --strict SHA256SUMS) || return 1
  while read -r _ file; do
    if [[ ! $file =~ ^[a-zA-Z0-9_.+~%-]+\.deb$ ]]; then
      printf 'Invalid package filename in %s: %s\n' "$bundle" "$file" >&2
      return 1
    fi
    name=$(dpkg-deb -f "$bundle/$file" Package) || return 1
    version=$(dpkg-deb -f "$bundle/$file" Version) || return 1
    if [[ $name == "$package" ]]; then found=true; fi
    if installed "$name"; then
      current=$(dpkg-query -W -f='${Version}' "$name") || return 1
      if dpkg --compare-versions "$current" ge "$version"; then continue; fi
    fi
    installers+=("./$bundle/$file")
  done < "$bundle/SHA256SUMS"
}

install_bundled_vpn() {
  local package=$1 found=false
  local -a installers=()
  if installed "$package"; then already_installed; return 0; fi
  local bundle_root="vpn-debs/releases/$codename" dependency_bundle
  if [[ -d $bundle_root ]]; then
    dependency_bundle="$bundle_root/dependencies"
  else
    bundle_root=vpn-debs
    dependency_bundle="vpn-debs/dependencies/$codename"
  fi
  vpn_collect_debs "$bundle_root/$package" || return 1
  if [[ $found != true ]]; then
    printf 'VPN installer missing from bundle: %s\n' "$package" >&2
    return 1
  fi
  vpn_collect_debs "$dependency_bundle" || return 1
  # APT acquires local DEBs through its file method. Isolate repository
  # indexes to allow those files while preventing any mirror download.
  local offline="$scratch/vpn-apt"
  mkdir -p "$offline/lists" "$offline/sources.list.d" || return 1
  : > "$offline/sources.list" || return 1
  printf '  Installing %s from local packages…\n' "$package"
  apt_install --no-install-recommends \
    -o "Dir::Etc::sourcelist=$offline/sources.list" \
    -o "Dir::Etc::sourceparts=$offline/sources.list.d" \
    -o "Dir::State::lists=$offline/lists" \
    -o Dir::Cache::pkgcache= \
    -o Dir::Cache::srcpkgcache= \
    "${installers[@]}"
}
