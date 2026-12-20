#!/usr/bin/env bash
set -euo pipefail
# Print how to reach the Ceph dashboard, and its admin password.

source "$(dirname "$0")/config.sh"

PASSWORD=$(vagrant ssh -c \
  "kubectl -n rook-ceph get secret rook-ceph-dashboard-password -o jsonpath='{.data.password}' | base64 -d" 2>/dev/null) \
  || { echo "ERROR: dashboard password not available. Is the Ceph cluster up?"; exit 1; }

# The dashboard service is ClusterIP (HTTP, port 7000), so it needs a port-forward.
cat <<MSG
=== Ceph Dashboard ===
Run:      vagrant ssh -c 'kubectl -n rook-ceph port-forward svc/rook-ceph-mgr-dashboard 7000:7000 --address 0.0.0.0'
Open:     http://${MASTER_IP}:7000
Username: admin
Password: ${PASSWORD}
MSG
