#!/usr/bin/env bash
set -euo pipefail

MARKER="/var/lib/rook-vagrant/.done-worker-join"
if [ -f "$MARKER" ]; then
  echo "Worker already joined, skipping."
  exit 0
fi

echo "=== Joining worker ${NODE_NAME} to cluster at ${API_ENDPOINT} ==="

# The master was initialised with this same fixed token (see 03-master-init.sh).
# Skipping CA pinning is acceptable on a private dev network.
kubeadm join "${API_ENDPOINT}" \
  --token="${JOIN_TOKEN}" \
  --discovery-token-unsafe-skip-ca-verification \
  --node-name="${NODE_NAME}"

touch "$MARKER"
echo "=== Worker ${NODE_NAME} joined cluster ==="
