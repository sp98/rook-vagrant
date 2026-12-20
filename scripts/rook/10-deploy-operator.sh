#!/usr/bin/env bash
set -euo pipefail

MARKER="/var/lib/rook-vagrant/.done-rook-operator"
if [ -f "$MARKER" ]; then
  echo "Rook operator already deployed, skipping."
  exit 0
fi

echo "=== Deploying Rook-Ceph operator ==="

source "$(dirname "$0")/rook-base.sh"

echo "Applying manifests from ${ROOK_BASE}"
kubectl apply -f "${ROOK_BASE}/crds.yaml" -f "${ROOK_BASE}/common.yaml"
# csi-operator.yaml only exists in newer Rook versions
if [ -f "${ROOK_BASE}/csi-operator.yaml" ] || curl -fsIL "${ROOK_BASE}/csi-operator.yaml" &>/dev/null; then
  kubectl apply -f "${ROOK_BASE}/csi-operator.yaml"
fi
kubectl apply -f "${ROOK_BASE}/operator.yaml"

echo "Using operator image: ${OPERATOR_IMAGE}"
kubectl -n rook-ceph set image deployment/rook-ceph-operator rook-ceph-operator="${OPERATOR_IMAGE}"
kubectl -n rook-ceph patch deployment rook-ceph-operator --type=json \
  -p="[{\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/imagePullPolicy\",\"value\":\"${PULL_POLICY}\"}]"

kubectl -n rook-ceph rollout status deployment/rook-ceph-operator --timeout=300s
kubectl -n rook-ceph get pods -l app=rook-ceph-operator

touch "$MARKER"
echo "=== Rook operator deployed ==="
