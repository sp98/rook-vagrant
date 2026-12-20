#!/usr/bin/env bash
set -euo pipefail
# Create the qcow2 OSD disk images (disks/<node>-osd<N>.qcow2) if missing.

source "$(dirname "$0")/config.sh"

mkdir -p "$DISK_DIR"
for node in $NODES; do
  for d in $(seq 0 $((DISK_COUNT - 1))); do
    disk="${DISK_DIR}/${node}-osd${d}.qcow2"
    if [ ! -f "$disk" ]; then
      echo "Creating disk: ${disk} (${DISK_SIZE})"
      qemu-img create -q -f qcow2 "$disk" "$DISK_SIZE"
    fi
  done
done
