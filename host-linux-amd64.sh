#!/usr/bin/env bash
set -euo pipefail

host_run_vm() {
  local target="$1"
  local guest="$2"
  local mode="$3"
  shift 3

  local config_files=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --)
        shift
        break
        ;;
      *)
        config_files+=("$1")
        shift
        ;;
    esac
  done

  local extra_args=("$@")

  local qemu_bin="${QEMU_BIN:-/usr/bin/qemu-system-x86_64}"
  if [[ ! -x "$qemu_bin" ]]; then
    qemu_bin="$(command -v qemu-system-x86_64 || true)"
  fi
  [[ -n "$qemu_bin" ]] || die "qemu-system-x86_64 not found"

  local qemu_args=(
    -nodefaults
    -S
    -vga none
    -display none
    -bios none
    -boot strict=on
  )

  local cfg
  for cfg in "${config_files[@]}"; do
    qemu_args+=(-readconfig "$cfg")
  done

  if [[ ${#extra_args[@]} -gt 0 ]]; then
    qemu_args+=("${extra_args[@]}")
  fi

  log "qemu binary: $qemu_bin"
  log "launching linux-amd64/${guest} (${mode})"

  exec "$qemu_bin" "${qemu_args[@]}"
}


