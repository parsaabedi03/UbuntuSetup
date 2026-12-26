download() {
  local meter=--silent
  if [[ ${3:-} == progress ]]; then
    printf '  Downloading %s…\n' "${2##*/}"
    if [[ ${show_download_progress:-false} == true ]]; then meter=--progress-bar; fi
  fi
  curl --proto '=https' --proto-redir '=https' --fail --show-error "$meter" --location \
    --retry 2 --connect-timeout 15 --max-time 1200 --output "$2" "$1"
}

install_deb() {
  local package=$1 url=$2 path="$scratch/$1.deb"
  if installed "$package"; then already_installed; return 0; fi
  download "$url" "$path" progress || return 1
  printf '  Checking %s package metadata…\n' "$package"
  if [[ $(dpkg-deb -f "$path" Package) != "$package" ]]; then
    printf 'Unexpected package name in %s\n' "${path##*/}" >&2
    return 1
  fi
  printf '  Installing %s with APT…\n' "$package"
  apt_install "$path"
}

install_appimage() {
  local command=$1 label=${2//_/ } url=$3
  local app_dir="$HOME/.local/opt/$1" desktop="$HOME/.local/share/applications/$1.desktop"
  if command -v "$command" >/dev/null; then already_installed; return 0; fi
  if [[ ! -x "$app_dir/$command.AppImage" ]]; then
    download "$url" "$scratch/$command.AppImage" progress || return 1
    if [[ $(file -b "$scratch/$command.AppImage") != ELF* ]]; then
      printf 'The downloaded file for %s is not an executable AppImage.\n' "$label" >&2
      return 1
    fi
    printf '  Installing %s AppImage…\n' "$label"
    install -D -m 0755 "$scratch/$command.AppImage" "$app_dir/$command.AppImage" || return 1
  fi
  printf '  Setting up the launcher for %s…\n' "$label"
  mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications" || return 1
  if [[ ! -e "$HOME/.local/bin/$command" ]]; then
    ln -s "$app_dir/$command.AppImage" "$HOME/.local/bin/$command" || return 1
  fi
  if [[ ! -e $desktop ]]; then
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec="%s"\nTerminal=false\n' \
      "$label" "$app_dir/$command.AppImage" > "$desktop"
  fi
}

install_neovim() {
  if command -v nvim >/dev/null; then already_installed; return 0; fi
  local target="$HOME/.local/opt/nvim-linux-x86_64"
  download https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz "$scratch/nvim.tar.gz" &&
    tar -xzf "$scratch/nvim.tar.gz" -C "$scratch" &&
    mkdir -p "$HOME/.local/opt" "$HOME/.local/bin" &&
    mv -T "$scratch/nvim-linux-x86_64" "$target" &&
    ln -s "$target/bin/nvim" "$HOME/.local/bin/nvim"
}

install_xampp() {
  if [[ -x /opt/lampp/lampp ]]; then already_installed; return 0; fi
  local url=https://downloads.sourceforge.net/project/xampp/XAMPP%20Linux/8.2.37/xampp-linux-x64-8.2.37-0-installer.run
  download "$url" "$scratch/xampp.run" &&
    [[ $(file -b "$scratch/xampp.run") == ELF* ]] &&
    chmod 0755 "$scratch/xampp.run" &&
    sudo "$scratch/xampp.run" --mode unattended --unattendedmodeui none &&
    [[ -x /opt/lampp/lampp ]]
}

install_hideme() {
  if [[ -x /opt/hide.me/hide.me ]]; then already_installed; return 0; fi
  local installer url
  url=$(curl --proto '=https' -fsSL --max-time 30 https://api.github.com/repos/eventure/hide.client.linux/releases/latest |
    jq -er '[.assets[] | select(.name | test("^hide\\.me-linux-amd64-.*\\.tar\\.gz$")) | .browser_download_url] | if length == 1 then .[0] else empty end') ||
    return 1
  download "$url" "$scratch/hideme.tar.gz" &&
    mkdir "$scratch/hideme" &&
    tar -xzf "$scratch/hideme.tar.gz" -C "$scratch/hideme" || return 1
  installer=$(find "$scratch/hideme" -type f -name install.sh -print -quit)
  [[ -n $installer ]] && (cd -- "$(dirname -- "$installer")" && sudo bash ./install.sh)
}

install_xray() {
  if command -v xray >/dev/null; then already_installed; return 0; fi
  if has_candidate xray; then apt_install xray && return 0; fi
  download https://github.com/XTLS/Xray-core/releases/latest/download/Xray-linux-64.zip "$scratch/xray.zip" &&
    unzip -q "$scratch/xray.zip" -d "$scratch/xray" &&
    sudo install -d -m 0755 /usr/local/share/xray &&
    sudo install -m 0644 "$scratch/xray/"{geoip.dat,geosite.dat} /usr/local/share/xray/ &&
    sudo install -m 0755 "$scratch/xray/xray" /usr/local/bin/xray
}

install_volta_runtime() {
  if [[ -x "$VOLTA_HOME/bin/volta" ]]; then already_installed; return 0; fi
  download https://get.volta.sh "$scratch/volta.sh" &&
    bash "$scratch/volta.sh" &&
    [[ -x "$VOLTA_HOME/bin/volta" ]]
}

install_volta_tool() {
  local spec=$1 command=${1%@*} version=${1##*@} current
  current=$(cd "$scratch" && "$VOLTA_HOME/bin/$command" --version 2>/dev/null) || current=
  if [[ ${current#v} == "$version" ]]; then
    already_installed
    return 0
  fi
  (cd "$scratch" && "$VOLTA_HOME/bin/volta" install "$spec")
}

persist_volta_pnpm() {
  local startup setting='export VOLTA_FEATURE_PNPM=1' changed=false
  for startup in "$HOME/.bashrc" "$HOME/.zshrc"; do
    if [[ $startup == "$HOME/.zshrc" && ! -f $startup && ${SHELL##*/} != zsh ]]; then
      continue
    fi
    if ! grep -Fxq "$setting" "$startup" 2>/dev/null; then
      printf '\n%s\n' "$setting" >> "$startup" || return 1
      changed=true
    fi
  done
  if [[ $changed == false ]]; then already_installed; fi
}

setup_volta() {
  export VOLTA_HOME="${VOLTA_HOME:-$HOME/.volta}"
  export VOLTA_FEATURE_PNPM=1
  export PATH="$VOLTA_HOME/bin:$PATH"

  local tool failures_before=${#failures[@]}
  run_step Volta install_volta_runtime
  if (( ${#failures[@]} > failures_before )); then return 1; fi
  while read -r tool; do
    run_step "Volta: $tool" install_volta_tool "$tool"
    if (( ${#failures[@]} > failures_before )); then return 1; fi
  done < <(read_list packages/volta.txt)
  run_step 'Volta pnpm shell configuration' persist_volta_pnpm
  (( ${#failures[@]} == failures_before ))
}

setup_node_tools() {
  local npm_binary tool name version current prefix="$HOME/.local"
  local installed_tools=
  npm_binary=$(command -v npm || true)
  export VOLTA_HOME="${VOLTA_HOME:-$HOME/.volta}"
  if [[ -x "$VOLTA_HOME/bin/volta" ]]; then
    installed_tools=$("$VOLTA_HOME/bin/volta" list all 2>>"$run_log") || installed_tools=
  fi
  if [[ -n $npm_binary ]] && ! "$npm_binary" --version >>"$run_log" 2>&1; then
    npm_binary=
  fi
  while read -r tool; do
    name=${tool%@*}
    version=${tool##*@}
    if awk -v tool="$tool" '$2 == tool {found=1} END {exit !found}' <<< "$installed_tools"; then
      record_status 'ALREADY INSTALLED' "Node tool: $tool"
    elif [[ -z $npm_binary ]]; then
      record_status SKIPPED "Node tool: $tool" 'Requires an existing working npm installation.'
    else
      current=$(jq -r '.version // empty' "$prefix/lib/node_modules/$name/package.json" 2>/dev/null || true)
      if [[ $current == "$version" ]]; then
        record_status 'ALREADY INSTALLED' "Node tool: $tool"
      else
        run_step "Node tool: $tool" "$npm_binary" install --global --prefix "$prefix" "$tool"
      fi
    fi
  done < <(read_list packages/node-tools.txt)
}
