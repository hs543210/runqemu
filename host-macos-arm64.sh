#!/usr/bin/env bash
set -euo pipefail

host_macos_default_qemu_bin() {
  local qemu_bin="${QEMU_BIN:-}"
  if [[ -n "$qemu_bin" && -x "$qemu_bin" ]]; then
    printf '%s\n' "$qemu_bin"
    return 0
  fi

  qemu_bin="$(command -v qemu-system-aarch64 || true)"
  [[ -n "$qemu_bin" ]] || die "qemu-system-aarch64 not found"
  printf '%s\n' "$qemu_bin"
}

host_macos_find_firmware_code() {
  local candidates=(
    "${QEMU_EFI_CODE:-}"
    /opt/homebrew/share/qemu/edk2-aarch64-code.fd
    /opt/homebrew/share/qemu/edk2-arm-code.fd
    /usr/local/share/qemu/edk2-aarch64-code.fd
    /usr/local/share/qemu/edk2-arm-code.fd
  )

  local f
  for f in "${candidates[@]}"; do
    [[ -n "$f" && -f "$f" ]] && { printf '%s\n' "$f"; return 0; }
  done

  die "unable to find AArch64 EFI code firmware; set QEMU_EFI_CODE"
}

host_macos_maybe_seed_vars() {
  local vars_firmware="$1"

  if [[ -f "$vars_firmware" ]]; then
    return 0
  fi

  mkdir -p "$(dirname "$vars_firmware")"

  local seed_candidates=(
    /opt/homebrew/share/qemu/edk2-aarch64-vars.fd
    /opt/homebrew/share/qemu/edk2-arm-vars.fd
    /usr/local/share/qemu/edk2-aarch64-vars.fd
    /usr/local/share/qemu/edk2-arm-vars.fd
  )

  local seed
  for seed in "${seed_candidates[@]}"; do
    if [[ -f "$seed" ]]; then
      cp "$seed" "$vars_firmware"
      log "seeded vars firmware: $seed -> $vars_firmware"
      return 0
    fi
  done

  die "could not seed vars firmware file at $vars_firmware"
}

host_macos_ensure_disk() {
  local guest="$1"
  local disk_path

  case "$guest" in
    debian)
      disk_path="${DEBIAN_DISK:-/Users/hs/disks/macos-arm64/debian.qcow2}"
      ;;
    fedora)
      disk_path="${FEDORA_DISK:-/Users/hs/disks/macos-arm64/fedora.qcow2}"
      ;;
    *)
      return 0
      ;;
  esac

  if [[ -f "$disk_path" ]]; then
    return 0
  fi

  if [[ "${CREATE_DISK_IF_MISSING:-0}" != "1" ]]; then
    die "disk missing: $disk_path — set CREATE_DISK_IF_MISSING=1 to auto-create"
  fi

  local qemu_img
  qemu_img="$(command -v qemu-img || true)"
  [[ -n "$qemu_img" ]] || die "qemu-img not found"

  mkdir -p "$(dirname "$disk_path")"
  "$qemu_img" create -f qcow2 "$disk_path" "${DISK_SIZE:-40G}"
  log "created disk: $disk_path"
}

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

  local qemu_bin
  qemu_bin="$(host_macos_default_qemu_bin)"

  host_macos_ensure_disk "$guest"

  local firmware_code
  firmware_code="$(host_macos_find_firmware_code)"

  local firmware_vars="${QEMU_EFI_VARS:-firmware/macos-arm64/QEMU_VARS.fd}"
  host_macos_maybe_seed_vars "$firmware_vars"

  local qmp_sock="/tmp/qemu-macos-arm64-${guest}.qmp.sock"

  local qemu_args=(
    -accel hvf
    -cpu host
    -M virt,highmem=on
    -smp 4
    -m "${VM_MEMORY_MB:-8192}"
    -display none
    -monitor stdio
    -qmp "unix:${qmp_sock},server,nowait"
    -drive "if=pflash,format=raw,readonly=on,file=${firmware_code}"
    -drive "if=pflash,format=raw,file=${firmware_vars}"
  )
# -smp cpus=4,sockets=1,cores=2,threads=2

  local cfg
  for cfg in "${config_files[@]}"; do
    qemu_args+=(-readconfig "$cfg")
  done

  if [[ ${#extra_args[@]} -gt 0 ]]; then
    qemu_args+=("${extra_args[@]}")
  fi

  local socket_vmnet_client
  socket_vmnet_client="$(command -v socket_vmnet_client || true)"
  [[ -n "$socket_vmnet_client" ]] || die "socket_vmnet_client not found"

  local vmnet_sock="${SOCKET_VMNET_SOCK:-/var/run/socket_vmnet}"
  [[ -S "$vmnet_sock" ]] || die "socket_vmnet not running: $vmnet_sock not found — check launchd"

  log "qemu binary:    $qemu_bin"
  log "firmware code:  $firmware_code"
  log "firmware vars:  $firmware_vars"
  log "qmp socket:     $qmp_sock"
  log "vmnet socket:   $vmnet_sock"
  log "launching ${target}/${guest} (${mode})"

  exec "$socket_vmnet_client" "$vmnet_sock" \
    "$qemu_bin" "${qemu_args[@]}"
}

