#!/usr/bin/env bash
set -euo pipefail

MARKER="/var/lib/rook-vagrant/.done-master-init"
if [ -f "$MARKER" ]; then
  echo "Master already initialized, skipping."
  exit 0
fi

echo "=== Initializing Kubernetes master on ${NODE_NAME} ==="

if [ "${CNI}" = "flannel" ] && [ "${STACK}" != "ipv4" ]; then
  echo "ERROR: cni 'flannel' is only set up for stack 'ipv4' here. Use calico for ${STACK}."
  exit 1
fi

# JOIN_TOKEN is a fixed bootstrap token (tmp/join-token on the host) that
# workers use to join; --token-ttl 0 keeps it valid for nodes added later.
kubeadm init \
  --apiserver-advertise-address="${API_IP}" \
  --pod-network-cidr="${POD_NETWORK_CIDR}" \
  --service-cidr="${SERVICE_CIDR}" \
  --node-name="${NODE_NAME}" \
  --token="${JOIN_TOKEN}" \
  --token-ttl=0

# kubectl for root and the vagrant user
for home in /root /home/vagrant; do
  mkdir -p "${home}/.kube"
  cp /etc/kubernetes/admin.conf "${home}/.kube/config"
done
chown -R vagrant:vagrant /home/vagrant/.kube

echo "Installing CNI: ${CNI}"
case "${CNI}" in
  calico)
    kubectl create -f "https://raw.githubusercontent.com/projectcalico/calico/v${CALICO_VERSION}/manifests/tigera-operator.yaml"

    echo "Waiting for Installation CRD to be registered..."
    until kubectl get crd installations.operator.tigera.io &>/dev/null; do
      sleep 2
    done
    kubectl wait --for=condition=Established crd/installations.operator.tigera.io --timeout=60s

    # One IP pool per pod CIDR (one for ipv4/ipv6, two for dual-stack)
    IP_POOLS=""
    for cidr in ${POD_CIDRS}; do
      IP_POOLS+="
    - cidr: ${cidr}
      encapsulation: VXLANCrossSubnet
      natOutgoing: Enabled
      nodeSelector: all()"
    done

    kubectl apply -f - <<YAML
apiVersion: operator.tigera.io/v1
kind: Installation
metadata:
  name: default
spec:
  calicoNetwork:
    ipPools:${IP_POOLS}
YAML
    ;;
  flannel)
    kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
    ;;
  *)
    echo "ERROR: Unknown CNI '${CNI}'. Supported: calico, flannel"
    exit 1
    ;;
esac

touch "$MARKER"
echo "=== Kubernetes master initialized ==="
