#!/usr/bin/env bash
set -euo pipefail
# Usage: expand-disks.sh <+N[M|G|T]> [node-name]      e.g. expand-disks.sh +10G
# Grows every OSD disk (optionally on one node only). Running VMs are resized
# live through QEMU's QMP socket; the guest sees the new size immediately.

SIZE="${1:?Usage: expand-disks.sh <+N[M|G|T]> [node-name]}"
TARGET_NODE="${2:-}"

source "$(dirname "$0")/config.sh"

if [[ ! "$SIZE" =~ ^\+([0-9]+)([MGT])$ ]]; then
  echo "ERROR: size must look like +10G (units: M, G, T)"
  exit 1
fi
case "${BASH_REMATCH[2]}" in
  M) ADD_BYTES=$((BASH_REMATCH[1] << 20)) ;;
  G) ADD_BYTES=$((BASH_REMATCH[1] << 30)) ;;
  T) ADD_BYTES=$((BASH_REMATCH[1] << 40)) ;;
esac

# Send one QMP command to a running VM; prints QEMU's reply.
qmp() {
  { echo '{"execute":"qmp_capabilities"}'; sleep 0.2; echo "$2"; sleep 0.3; } \
    | nc -U "$1" 2>/dev/null | tail -1
}

for node in $NODES; do
  if [ -n "$TARGET_NODE" ] && [ "$TARGET_NODE" != "$node" ]; then continue; fi
  sock="${DISK_DIR}/${node}-qmp.sock"

  for d in $(seq 0 $((DISK_COUNT - 1))); do
    disk="${DISK_DIR}/${node}-osd${d}.qcow2"
    current=$(qemu-img info -U --output=json "$disk" | ruby -rjson -e 'puts JSON.parse(STDIN.read)["virtual-size"]')
    new=$((current + ADD_BYTES))
    echo "Expanding ${node} osd${d}: $((current >> 20))M -> $((new >> 20))M"

    reply=""
    if [ -S "$sock" ]; then
      reply=$(qmp "$sock" "{\"execute\":\"block_resize\",\"arguments\":{\"device\":\"osd${d}\",\"size\":${new}}}" || true)
    fi
    if [[ "$reply" == *'"return"'* ]]; then
      echo "  resized live (QMP)"
    elif [ -n "$reply" ]; then
      echo "  ERROR: QMP block_resize failed: ${reply}"
      exit 1
    else
      # VM not running. (If it is running after all, qemu-img refuses: the image is locked.)
      qemu-img resize -q "$disk" "$new"
      echo "  resized offline (qemu-img)"
    fi
  done
done

echo ""
echo "Done. Restart the OSD pods so Ceph picks up the new capacity:"
echo "  kubectl -n rook-ceph delete pods -l app=rook-ceph-osd"
