#!/usr/bin/env bash
set -euo pipefail
# Pull images once on the host and cache them as tarballs in images/. Every
# node imports images/*.tar at boot, so the VMs don't each download them again:
#   - Ceph (>1 GB): otherwise pulled separately by all nodes on every 'make up'
#   - Calico: pulled from quay.io and re-tagged docker.io/... to avoid Docker
#     Hub rate limits

source "$(dirname "$0")/config.sh"
mkdir -p images

# save_images <tarball> <ref>...   (refs are what the nodes will ask for)
save_images() {
  local tarball="$1"; shift
  # podman needs -m to put several images in one archive; docker does it by default
  local multi=""
  if [[ "$CONTAINER_RUNTIME" == *podman* ]]; then multi="-m"; fi
  $CONTAINER_RUNTIME save $multi -o "$tarball" "$@"
  echo "Saved ${tarball}"
}

CEPH_TARBALL="images/ceph-$(echo "${CEPH_IMAGE##*/}" | tr ':' '-').tar"
if [ ! -f "$CEPH_TARBALL" ]; then
  echo "Pulling ${CEPH_IMAGE}..."
  $CONTAINER_RUNTIME pull --platform linux/arm64 "$CEPH_IMAGE"
  save_images "$CEPH_TARBALL" "$CEPH_IMAGE"
fi

CALICO_TARBALL="images/calico-v${CALICO_VERSION}.tar"
if [ "$CNI" = "calico" ] && [ ! -f "$CALICO_TARBALL" ]; then
  REFS=()
  for img in node cni typha kube-controllers csi node-driver-registrar pod2daemon-flexvol; do
    ref="calico/${img}:v${CALICO_VERSION}"
    echo "Pulling quay.io/${ref}..."
    $CONTAINER_RUNTIME pull --platform linux/arm64 "quay.io/${ref}"
    $CONTAINER_RUNTIME tag "quay.io/${ref}" "docker.io/${ref}"
    REFS+=("docker.io/${ref}")
  done
  save_images "$CALICO_TARBALL" "${REFS[@]}"
fi
