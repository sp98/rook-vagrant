#!/usr/bin/env bash
set -euo pipefail

# Runs on the master AFTER all VMs are up and workers have joined
# ('make up' calls it once 'vagrant up' completes). Safe to re-run.

source /root/rook-env.sh

echo "=== Waiting for all ${NODE_COUNT} nodes to be Ready ==="
for i in $(seq 1 60); do
  READY=$(kubectl get nodes --no-headers 2>/dev/null | grep -c ' Ready' || true)
  if [ "$READY" -ge "$NODE_COUNT" ]; then break; fi
  echo "Nodes ready: ${READY}/${NODE_COUNT} ($i/60)"
  sleep 10
done
kubectl get nodes -o wide
if [ "$READY" -lt "$NODE_COUNT" ]; then
  echo "ERROR: only ${READY}/${NODE_COUNT} nodes are Ready. Check the CNI pods: kubectl get pods -A"
  exit 1
fi

# Let Rook schedule mons/OSDs on the master too
kubectl taint nodes "${CLUSTER_NAME}-master" node-role.kubernetes.io/control-plane:NoSchedule- 2>/dev/null || true
kubectl label nodes -l '!node-role.kubernetes.io/control-plane' node-role.kubernetes.io/worker="" --overwrite

ROOK=/vagrant/scripts/rook
"$ROOK/10-deploy-operator.sh"
"$ROOK/11-deploy-cluster.sh"
if [ "${OBJECT_STORE}" = "true" ]; then "$ROOK/12-deploy-objectstore.sh"; fi
if [ "${MONITORING}" = "true" ]; then "$ROOK/13-deploy-monitoring.sh"; fi
"$ROOK/14-wait-healthy.sh"

echo "=== Post-provision complete ==="
