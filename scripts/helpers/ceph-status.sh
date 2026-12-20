#!/usr/bin/env bash
set -euo pipefail
# Ceph health, OSD status and OSD tree, via the toolbox pod.

source "$(dirname "$0")/config.sh"

vagrant ssh -c '
  if ! kubectl -n rook-ceph get deploy/rook-ceph-tools &>/dev/null; then
    echo "Toolbox not deployed. Set rook.toolbox: true in config.yaml"; exit 1
  fi
  for cmd in "status" "osd status" "osd tree"; do
    echo "=== ceph $cmd ==="
    kubectl -n rook-ceph exec deploy/rook-ceph-tools -- ceph $cmd
    echo
  done'
