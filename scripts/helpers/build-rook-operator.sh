#!/usr/bin/env bash
set -euo pipefail
# Usage: build-rook-operator.sh [--build-only] [rook-source-dir]
#
# Builds the Rook operator image from local source, loads it into every node,
# copies the matching CRD/RBAC manifests to the master, and (unless
# --build-only) switches the running operator to the new image.
#
# Settings come from config.yaml (rook.rook_source_dir, custom_image_tag,
# container_runtime); the source dir can be overridden by the argument.

BUILD_ONLY=false
if [ "${1:-}" = "--build-only" ]; then
  BUILD_ONLY=true
  shift
fi

source "$(dirname "$0")/config.sh"

ROOK_SRC="${1:-$ROOK_SOURCE_DIR}"
ROOK_SRC="${ROOK_SRC/#\~/$HOME}"
if [ ! -f "$ROOK_SRC/deploy/examples/crds.yaml" ]; then
  echo "ERROR: no Rook source tree at ${ROOK_SRC}"
  echo "Set rook.rook_source_dir in config.yaml or pass the path as an argument."
  exit 1
fi

IMAGE="docker.io/rook/ceph:${CUSTOM_IMAGE_TAG}"
BUILD_IMAGE="local/ceph-$(uname -m)" # what Rook's Makefile names its output
TARBALL="$(mktemp -d)/rook-ceph.tar"

echo "=== Building Rook operator from ${ROOK_SRC} (${CONTAINER_RUNTIME}) ==="
make -C "$ROOK_SRC" BUILD_REGISTRY=local IMAGES="ceph" build  # "build" = linux/<host arch>; build.all only works on amd64 hosts
$CONTAINER_RUNTIME tag "$BUILD_IMAGE" "$IMAGE"
$CONTAINER_RUNTIME save "$IMAGE" -o "$TARBALL"

for node in $NODES; do
  echo "Loading image -> ${node}"
  vagrant ssh "$node" -c "sudo ctr -n k8s.io images import -" < "$TARBALL"
done
rm -f "$TARBALL"

# 10-deploy-operator.sh applies these instead of the upstream release manifests
echo "Copying deploy manifests to the master..."
COPYFILE_DISABLE=1 tar -C "$ROOK_SRC/deploy/examples" -cf - crds.yaml common.yaml operator.yaml toolbox.yaml \
    $(cd "$ROOK_SRC/deploy/examples" && ls csi-operator.yaml 2>/dev/null) \
  | vagrant ssh -c "sudo mkdir -p /tmp/rook-custom-manifests && sudo tar -C /tmp/rook-custom-manifests -xf -"

if [ "$BUILD_ONLY" = "true" ]; then
  echo "=== Image rook/ceph:${CUSTOM_IMAGE_TAG} built and loaded ==="
  exit 0
fi

echo "Switching the operator to the new image..."
vagrant ssh -c "
  kubectl -n rook-ceph set image deployment/rook-ceph-operator rook-ceph-operator=rook/ceph:${CUSTOM_IMAGE_TAG}
  kubectl -n rook-ceph patch deployment rook-ceph-operator --type=json \
    -p='[{\"op\":\"replace\",\"path\":\"/spec/template/spec/containers/0/imagePullPolicy\",\"value\":\"Never\"}]'
  kubectl -n rook-ceph rollout restart deployment/rook-ceph-operator
  kubectl -n rook-ceph rollout status deployment/rook-ceph-operator --timeout=300s
  kubectl -n rook-ceph get pods -l app=rook-ceph-operator"
echo "=== Custom Rook operator deployed ==="
