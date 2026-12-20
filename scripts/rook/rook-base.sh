# Sourced by the deploy scripts: where the Rook manifests come from, and which
# operator image goes with them.
#
# Custom build: 'make build-rook-operator' copied the manifests from the source
# tree to the master so they match the image. Otherwise use the upstream release.
CUSTOM_MANIFESTS="/tmp/rook-custom-manifests"
if [ "${CUSTOM_BUILD}" = "true" ] && [ -d "$CUSTOM_MANIFESTS" ]; then
  ROOK_BASE="$CUSTOM_MANIFESTS"
  OPERATOR_IMAGE="rook/ceph:${CUSTOM_IMAGE_TAG}"
  PULL_POLICY="Never" # image only exists in the nodes' containerd, not in a registry
else
  ROOK_VERSION=$(echo "${ROOK_OPERATOR_IMG}" | grep -oP 'v[\d.]+' || echo "v1.16.5")
  ROOK_BASE="https://raw.githubusercontent.com/rook/rook/${ROOK_VERSION}/deploy/examples"
  OPERATOR_IMAGE="${ROOK_OPERATOR_IMG}"
  PULL_POLICY="IfNotPresent"
fi
