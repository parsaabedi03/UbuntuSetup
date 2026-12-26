record_status() {
  local status=$1 label=$2 detail=${3:-}
  results+=("$status | $label${detail:+ | $detail}")
  printf '  %s | %s%s\n' "$status" "$label" "${detail:+ | $detail}"
  if [[ $status == FAILED ]]; then failures+=("$label"); fi
}

already_installed() {
  step_already=true
}

show_stage() {
  (( stage_number += 1 ))
  printf '\n[%d/%d] %s\n' "$stage_number" "$stage_total" "$1" | tee -a "$run_log"
}

run_live() {
  local capture=$1 stream logger command_status=0
  shift
  # Keep the command in this shell so it can update the install report.
  exec {stream}> >(tee -a "$run_log" "$capture")
  logger=$!
  "$@" >&"$stream" 2>&1 || command_status=$?
  exec {stream}>&-
  wait "$logger" || return 1
  return "$command_status"
}

run_step() {
  local label=$1 status output step_already=false
  shift
  output=$(mktemp "$scratch/step.XXXXXXXX") || return 1
  printf '\n== %s ==\n' "$label" | tee -a "$run_log"
  if run_live "$output" "$@"; then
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
}

print_report() {
  printf '\nInstallation report\n'
  if (( ${#results[@]} )); then
    printf '  %s\n' "${results[@]}"
    printf '%s\n' "${results[@]}" >> "$run_log"
  fi
  printf 'Full log: %s\n' "$run_log"
}
