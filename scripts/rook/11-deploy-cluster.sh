#!/usr/bin/env bash
set -euo pipefail

MARKER="/var/lib/rook-vagrant/.done-rook-cluster"
if [ -f "$MARKER" ]; then
  echo "Rook cluster already deployed, skipping."
  exit 0
fi

echo "=== Deploying CephCluster (mode: ${OSD_MODE}) ==="

MANIFEST_DIR="/vagrant/manifests/rook"

if [ "${OSD_MODE}" = "pvc" ]; then
  kubectl apply -f "${MANIFEST_DIR}/local-pv.yaml"

  # One local block PV per OSD disk on each node. Disks are addressed by their
  # QEMU serial (OSD0, OSD1, ...): /dev/vdX letters are not stable, and the boot
  # disk is not necessarily vda.
  for node in ${NODES}; do
    for disk_idx in $(seq 0 $((DISK_COUNT - 1))); do
      device="/dev/disk/by-id/virtio-OSD${disk_idx}"
      kubectl apply -f - <<YAML
apiVersion: v1
kind: PersistentVolume
metadata:
  name: ${node}-osd${disk_idx}
spec:
  capacity:
    storage: ${DISK_SIZE}
  volumeMode: Block
  accessModes:
    - ReadWriteOnce
  persistentVolumeReclaimPolicy: Delete
  storageClassName: local-storage
  local:
    path: ${device}
  nodeAffinity:
    required:
      nodeSelectorTerms:
        - matchExpressions:
            - key: kubernetes.io/hostname
              operator: In
              values:
                - ${node}
YAML
    done
  done

  export OSD_PVC_COUNT=$((NODE_COUNT * DISK_COUNT)) OSD_PVC_SIZE="${DISK_SIZE}"
fi

envsubst < "${MANIFEST_DIR}/cluster-${OSD_MODE}.yaml" | kubectl apply -f -

# RBD pool + StorageClass
kubectl apply -f "${MANIFEST_DIR}/storageclass-block.yaml"

if [ "${TOOLBOX}" = "true" ]; then
  # Rook's own toolbox manifest, pinned to the cluster's Ceph image
  echo "Deploying Ceph toolbox..."
  source "$(dirname "$0")/rook-base.sh"
  kubectl apply -f "${ROOK_BASE}/toolbox.yaml"
  kubectl -n rook-ceph set image deployment/rook-ceph-tools rook-ceph-tools="${CEPH_IMAGE}"
fi

touch "$MARKER"
echo "=== CephCluster deployed ==="
