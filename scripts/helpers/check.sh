#!/usr/bin/env bash
set -uo pipefail
# Verify host prerequisites. Reports every problem (with its fix), not just the first.

source "$(dirname "$0")/config.sh" || exit 1

FAILED=0
check() { # check <description> <fix> <command...>
  local desc="$1" fix="$2"; shift 2
  if "$@" >/dev/null 2>&1; then
    echo "  ok       ${desc}"
  else
    echo "  MISSING  ${desc}"
    echo "           fix: ${fix}"
    FAILED=1
  fi
}

BREW="$(brew --prefix 2>/dev/null || echo /opt/homebrew)"

echo "=== Checking prerequisites ==="
check "Apple Silicon host"      "this setup only supports arm64 Macs (HVF)"   test "$(uname -m)" = arm64
check "qemu"                    "brew install qemu"                           command -v qemu-system-aarch64 qemu-img
check "vagrant"                 "brew install --cask vagrant"                 command -v vagrant
check "vagrant-qemu plugin"     "vagrant plugin install vagrant-qemu"         bash -c "vagrant plugin list | grep -q vagrant-qemu"
check "socket_vmnet installed"  "brew install socket_vmnet"                   test -x "$BREW/opt/socket_vmnet/bin/socket_vmnet_client"
check "socket_vmnet running"    "sudo brew services start socket_vmnet"       test -S "$BREW/var/run/socket_vmnet"

# The container runtime pre-pulls the Ceph/Calico images and builds Rook.
check "${CONTAINER_RUNTIME} running (to pre-pull images / build Rook)" \
      "install/start ${CONTAINER_RUNTIME}, or change rook.container_runtime in config.yaml" \
      "$CONTAINER_RUNTIME" info

if [ "$CUSTOM_BUILD" = "true" ]; then
  check "Rook source at ${ROOK_SOURCE_DIR}" \
        "set rook.rook_source_dir in config.yaml (or custom_build: false)" \
        test -f "$ROOK_SOURCE_DIR/deploy/examples/crds.yaml"
  check "go (to build Rook)" "brew install go" command -v go
fi

if [ "$FAILED" = 1 ]; then
  echo "Some prerequisites are missing."
  exit 1
fi
echo "All prerequisites met."
