record_status() {
  local status=$1 label=$2 detail=${3:-}
  results+=("$status | $label${detail:+ | $detail}")
  if [[ $status == FAILED ]]; then failures+=("$label"); fi
}

already_installed() {
  step_already=true
}

run_step() {
  local label=$1 status output step_already=false
  shift
  output=$(mktemp "$scratch/step.XXXXXXXX") || return 1
  printf '\n== %s ==\n' "$label"
  if "$@" >"$output" 2>&1; then
    if [[ $step_already == true ]]; then
      record_status 'ALREADY INSTALLED' "$label"
    else
      if [[ $label == *'refresh'* || $label == 'APT key:'* || $label == 'APT source:'* || $label == *'repository'* || $label == 'Flatpak: Flathub' ]]; then
        record_status COMPLETED "$label"
      else
        record_status INSTALLED "$label"
      fi
    fi
  else
    status=$?
    record_status FAILED "$label" "exit $status — $(awk 'NF {last=$0} END {print last}' "$output")"
  fi
  printf '\n== %s ==\n' "$label" >> "$run_log"
  cat "$output" >> "$run_log"
  cat "$output"
}

print_report() {
  printf '\nInstallation report\n'
  if (( ${#results[@]} )); then
    printf '  %s\n' "${results[@]}"
    printf '%s\n' "${results[@]}" >> "$run_log"
  fi
  printf 'Full log: %s\n' "$run_log"
}
