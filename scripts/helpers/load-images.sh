#!/usr/bin/env bash
set -euo pipefail
# Import every images/*.tar into containerd on all running nodes.
# (At 'vagrant up' time the same tarballs are imported by a provisioner.)

source "$(dirname "$0")/config.sh"

shopt -s nullglob
TARBALLS=(images/*.tar)
if [ ${#TARBALLS[@]} -eq 0 ]; then
  echo "No image tarballs found in images/"
  exit 0
fi

for tarball in "${TARBALLS[@]}"; do
  for node in $NODES; do
    echo "Loading $(basename "$tarball") -> ${node}"
    vagrant ssh "$node" -c "sudo ctr -n k8s.io images import -" < "$tarball"
  done
done
echo "All images loaded."
