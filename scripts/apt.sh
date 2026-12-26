apt_with_progress() {
  sudo env DEBIAN_FRONTEND=noninteractive apt-get -o APT::Status-Fd=1 "$@" 2>&1 |
    awk '
      /^(dlstatus|pmstatus):/ && match($0, /:[0-9]+([.][0-9]+)?:/) {
        type = $0 ~ /^dlstatus:/ ? "Download" : "Install"
        percent = int(substr($0, RSTART+1, RLENGTH-2))
        detail = substr($0, RSTART+RLENGTH)
        if (type != previous_type || percent < previous_percent ||
            (percent == 100 && previous_percent != 100) ||
            (type == "Install" && detail != previous_detail) ||
            percent >= previous_percent + 5) {
          printf "  %-8s %3d%%  %s\n", type, percent, detail
          fflush()
          previous_type = type
          previous_percent = percent
          previous_detail = detail
        }
        next
      }
      { print; fflush() }
    '
}

apt_install() {
  apt_with_progress -o DPkg::Lock::Timeout=120 install --no-remove -y "$@"
}

installed() {
  [[ $(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) == installed ]]
}

install_missing_apt() {
  local package
  local -a pending=()
  for package in "$@"; do
    if ! installed "$package"; then pending+=("$package"); fi
  done
  if (( ${#pending[@]} )); then apt_install "${pending[@]}"; else already_installed; fi
}

install_package_list() {
  local package
  local -a pending=()
  local output
  while read -r package; do
    if installed "$package"; then
      record_status 'ALREADY INSTALLED' "APT: $package"
    else
      pending+=("$package")
    fi
  done < <(read_list "$1")
  if (( ${#pending[@]} == 0 )); then return 0; fi
  output=$(mktemp "$scratch/apt.XXXXXXXX")
  if run_live "$output" apt_install "${pending[@]}"; then
    for package in "${pending[@]}"; do record_status INSTALLED "APT: $package"; done
  else
    for package in "${pending[@]}"; do
      if installed "$package"; then
        record_status INSTALLED "APT: $package"
      else
        run_step "APT: $package" apt_install "$package"
      fi
    done
  fi
}

has_candidate() {
  apt-cache policy "$1" | awk '/Candidate:/ && $2 != "(none)" {found=1} END {exit !found}'
}

# Use only the target release's suite. A failed check leaves that repository out.
release_available() {
  curl --proto '=https' --proto-redir '=https' -fsSL --connect-timeout 10 --max-time 25 "$1/dists/$2/InRelease" -o /dev/null
}

add_repo() {
  local name=$1 uri=$2 suite=$3 component=$4 key_url=$5
  local ext=${6:-${key_url##*.}} key_file source_file
  key_file="/etc/apt/keyrings/ubuntu-setup-$name.$ext"
  source_file="/etc/apt/sources.list.d/ubuntu-setup-$name.sources"
  if [[ -e $source_file ]]; then return 0; fi
  release_available "$uri" "$suite" || return 1
  download "$key_url" "$scratch/$name.$ext" || return 1
  sudo install -m 0644 "$scratch/$name.$ext" "$key_file" || return 1
  printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: %s\nArchitectures: %s\nSigned-By: %s\n' \
    "$uri" "$suite" "$component" "$arch" "$key_file" > "$scratch/$name.sources"
  sudo install -m 0644 "$scratch/$name.sources" "$source_file"
}

install_source_template() {
  local file=$1 name target
  name=${file##*/}
  target="/etc/apt/sources.list.d/$name"
  if [[ -e $target ]]; then return 0; fi
  if [[ $name == touchegg-ubuntu-stable.sources ]]; then
    if [[ -e /etc/apt/sources.list.d/touchegg-ubuntu-stable-"$codename".sources ]]; then return 0; fi
    release_available https://ppa.launchpadcontent.net/touchegg/stable/ubuntu "$codename" || return 0
  fi
  sed "s/@CODENAME@/$codename/g" "$file" > "$scratch/$name" || return 1
  sudo install -m 0644 "$scratch/$name" "$target"
}

install_vendor_sources() {
  local file target
  sudo install -d -m 0755 /etc/apt/keyrings /usr/share/keyrings
  for file in apt/keys/*; do
    case ${file##*/} in
      packages.microsoft.gpg) target=/etc/apt/keyrings ;;
      *) target=/usr/share/keyrings ;;
    esac
    if [[ ! -e "$target/${file##*/}" ]]; then
      run_step "APT key: ${file##*/}" sudo install -m 0644 "$file" "$target/"
    fi
  done
  for file in apt/sources/*; do
    run_step "APT source: ${file##*/}" install_source_template "$file"
  done
  if [[ ! -e /etc/apt/sources.list.d/brave-browser-release.sources && ! -e /etc/apt/sources.list.d/brave-browser-release.list ]]; then
    run_step 'Brave repository' install_brave_source
  fi
  if [[ ! -e /etc/apt/sources.list.d/docker.sources && ! -e /etc/apt/sources.list.d/docker.list ]]; then
    add_repo docker https://download.docker.com/linux/ubuntu "$codename" stable https://download.docker.com/linux/ubuntu/gpg asc || true
  fi
  if [[ ! -e /etc/apt/sources.list.d/mongodb-org-8.0.list ]]; then
    add_repo mongodb https://repo.mongodb.org/apt/ubuntu "$codename/mongodb-org/8.0" multiverse https://www.mongodb.org/static/pgp/server-8.0.asc || true
  fi
  if [[ ! -e /etc/apt/sources.list.d/pgdg.sources && ! -e /etc/apt/sources.list.d/pgdg.list ]]; then
    add_repo postgresql https://apt.postgresql.org/pub/repos/apt "$codename-pgdg" main https://www.postgresql.org/media/keys/ACCC4CF8.asc || true
  fi
  if [[ ! -e /etc/apt/sources.list.d/cloudflared.list ]]; then
    run_step 'Cloudflared repository' add_repo cloudflared https://pkg.cloudflare.com/cloudflared any main https://pkg.cloudflare.com/cloudflare-main.gpg
  fi
  if [[ ! -e /etc/apt/sources.list.d/ngrok.list ]]; then
    run_step 'ngrok repository' add_repo ngrok https://ngrok-agent.s3.amazonaws.com bookworm main https://ngrok-agent.s3.amazonaws.com/ngrok.asc
  fi
}

install_brave_source() {
  local base=https://brave-browser-apt-release.s3.brave.com
  download "$base/brave-browser-archive-keyring.gpg" "$scratch/brave.gpg" &&
    download "$base/brave-browser.sources" "$scratch/brave.sources" &&
    sudo install -m 0644 "$scratch/brave.gpg" /usr/share/keyrings/brave-browser-archive-keyring.gpg &&
    sudo install -m 0644 "$scratch/brave.sources" /etc/apt/sources.list.d/brave-browser-release.sources
}

install_docker() {
  if installed docker.io; then
    install_missing_apt docker-buildx docker-compose-v2
  elif installed docker-ce || has_candidate docker-ce; then
    install_missing_apt docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  else
    printf 'Using Ubuntu Docker packages for %s.\n' "$codename"
    install_missing_apt docker.io docker-buildx docker-compose-v2
  fi
}

install_postgresql() {
  local package package_status
  while read -r package package_status; do
    if [[ $package =~ ^postgresql-[0-9]+$ && $package_status == installed ]]; then already_installed; return 0; fi
  done < <(dpkg-query -W -f='${Package} ${db:Status-Status}\n' 'postgresql-[0-9]*' 2>/dev/null || true)
  if has_candidate postgresql-18; then
    apt_install postgresql-18
  else
    printf 'Using the Ubuntu PostgreSQL version for %s.\n' "$codename"
    apt_install postgresql
  fi
}

install_mongodb() {
  local name=ubuntu-setup-mongodb
  if installed mongodb-org; then already_installed; return 0; fi
  if sudo docker --context default container inspect "$name" >/dev/null 2>&1; then
    already_installed
  elif has_candidate mongodb-org; then
    apt_install mongodb-org
  else
    printf 'Using the MongoDB Community 8.0 container for %s.\n' "$codename"
    sudo docker --context default run -d --name "$name" --restart unless-stopped \
      -p 127.0.0.1:27017:27017 -v "$name:/data/db" mongodb/mongodb-community-server:8.0-ubi9
  fi
}

install_system_info() {
  if command -v neofetch >/dev/null || command -v fastfetch >/dev/null; then already_installed; return 0; fi
  if has_candidate neofetch; then
    apt_install neofetch
  else
    apt_install fastfetch
  fi
}
