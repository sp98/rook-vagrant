# rook-vagrant

A multi-node Rook-Ceph development cluster on macOS Apple Silicon, built with
Vagrant and QEMU.

It exists for the cases a single-node minikube setup can't cover: encrypted
OSDs, multiple OSDs per device, IPv6 and dual-stack networking, PVC-based
OSDs, and testing an operator built from your own Rook checkout on real
separate nodes.

`make up` gives you:

- 3 Ubuntu 22.04 VMs (1 control-plane + 2 workers, all schedulable) with
  Kubernetes installed by kubeadm
- Calico networking on a real L2 network between the VMs
- Rook-Ceph with 3 mons, raw-disk OSDs on every node, an RBD pool and
  StorageClass, and the toolbox

## Prerequisites

An Apple Silicon Mac with [Homebrew](https://brew.sh), then:

```bash
brew install qemu socket_vmnet
brew install --cask vagrant
vagrant plugin install vagrant-qemu

# socket_vmnet provides the network between the VMs and runs as a root service
mkdir -p "$(brew --prefix)/var/run"
sudo brew services start socket_vmnet
```

You also need a container runtime on the host, `podman` or `docker`, running.
It is used to download the Ceph and Calico images once and, optionally, to
build Rook. Building Rook from source additionally needs `go`.

With the defaults the VMs use 12 GB of RAM and 6 CPUs in total.

Run `make check` at any time: it lists every missing prerequisite together
with the command that fixes it.

## Quick start

```bash
git clone https://github.com/sp98/rook-vagrant.git
cd rook-vagrant

make check        # verify prerequisites
make up           # create everything
make kubeconfig   # write ./kubeconfig for kubectl on your Mac

export KUBECONFIG=$PWD/kubeconfig
kubectl -n rook-ceph get pods
make ceph-status
```

The first `make up` takes roughly 25 minutes: it downloads the VM box,
caches about 2 GB of container images in `images/`, and installs Kubernetes on
each node. `make up` is safe to re-run; finished steps are skipped.

## Configuration

Every setting, with its default, is in
[`config.yaml.example`](config.yaml.example). Your `config.yaml` is merged on
top of it, so it only needs the keys you want to change. For example:

```yaml
# config.yaml
rook:
  encrypted_osds: true
  osds_per_device: 2
```

Settings are read when the cluster is created. To apply a change, run
`make destroy && make up`.

### Common scenarios

**Encrypted OSDs, several OSDs per disk**

```yaml
rook:
  encrypted_osds: true    # dm-crypt/LUKS
  osds_per_device: 2      # host mode only
```

**Operator built from your Rook checkout**

```yaml
rook:
  custom_build: true
  rook_source_dir: "~/path/to/rook"
  container_runtime: "podman"   # or docker
```

`make up` builds the operator image from that tree, loads it into every node
and deploys it with the CRDs and RBAC from the same tree. After changing code,
rebuild and roll out the operator on the running cluster with:

```bash
make build-rook-operator
```

**IPv6 or dual-stack**

```yaml
network:
  stack: "ipv6"   # ipv4 | ipv6 | dual
```

Needs `cni: calico` (the default).

**PVC-based OSDs**

```yaml
rook:
  osd_mode: "pvc"   # host | pvc
```

Creates one local PersistentVolume per OSD disk and a CephCluster that uses
`storageClassDeviceSets`.

**Cluster size**

```yaml
vm:
  count: 3        # 1 master + (count - 1) workers; Ceph needs 3
  cpus: 2
  memory: "4G"
disks:
  count: 2        # OSD disks per node
  size: "20G"
```

**Other versions**

```yaml
cluster:
  kubernetes_version: "1.32"
rook:
  operator_image: "rook/ceph:v1.16.5"       # used when custom_build is false
  ceph_image: "quay.io/ceph/ceph:v19.2.3"
```

**Object store and monitoring** can be enabled up front
(`rook.object_store: true`, `monitoring.enabled: true`) or added to a running
cluster with `make objectstore` and `make monitoring`.

> Tested end to end: host-mode OSDs with encryption, multiple OSDs per device
> and a custom operator build, on IPv4. IPv6, dual-stack, PVC mode, monitoring
> and the object store have not been run end to end yet; expect to debug.

## Commands

| Command | What it does |
|---|---|
| `make check` | Verify host prerequisites |
| `make up` | Create and provision the cluster (safe to re-run) |
| `make status` | VM state and Ceph status |
| `make ceph-status` | Ceph health, OSD status, OSD tree |
| `make kubeconfig` | Write `./kubeconfig` for kubectl on the host |
| `make ssh [NODE=<name>]` | SSH into a node (default: the master) |
| `make dashboard` | How to reach the Ceph dashboard, and its password |
| `make build-rook-operator [ROOK_SRC=<path>]` | Build Rook from source and roll it out |
| `make expand-osd SIZE=+10G` | Grow every OSD disk, live |
| `make load-images` | Import `images/*.tar` into all running nodes |
| `make objectstore` | Deploy a CephObjectStore (S3) |
| `make monitoring` | Deploy Prometheus and Grafana |
| `make halt` / `make resume` | Stop / start the VMs, keeping all state |
| `make destroy` | Delete the VMs and the OSD disks |

Nodes are named `<cluster name>-master`, `<cluster name>-worker1`, ... (by
default `rook-dev-master`, `rook-dev-worker1`, `rook-dev-worker2`) and have
the addresses `192.168.105.10`, `.11`, `.12`, reachable from your Mac.

## Troubleshooting

**`sudo brew services start socket_vmnet` fails with `Bootstrap failed: 5`,
or `make check` says socket_vmnet is not running.**
The service is registered but the daemon exited, usually because the
directory for its socket is missing. Check
`$(brew --prefix)/var/log/socket_vmnet/stderr`; if it says
`bind: No such file or directory`:

```bash
mkdir -p "$(brew --prefix)/var/run"
sudo launchctl kickstart -k system/sh.brew.socket_vmnet
```

**`make up` sits at `OSD pods running: 0/N` for several minutes.**
Normal: the mons start first and OSDs are only created once all three are in
quorum. If it doesn't move, look at the operator:

```bash
make ssh
kubectl -n rook-ceph get pods
kubectl -n rook-ceph logs deploy/rook-ceph-operator --tail=50
```

**The Rook build is killed or runs out of memory (podman).**
Give the podman machine more memory:

```bash
podman machine stop
podman machine set --memory 8192
podman machine start
```

**A step failed halfway.**
Fix the cause and run `make up` again; completed steps are skipped. To start
clean, run `make destroy && make up`. The cached images in `images/` are kept,
so a rebuild is much faster than the first run.

**Changed `ceph_image` or `calico_version`.**
`make up` caches the new version automatically. Old tarballs in `images/` are
still imported into every node, so delete the ones you no longer need.

## How it works

`make up` creates the OSD disk images, caches container images on the host,
boots the VMs one at a time and installs Kubernetes in each (Vagrant
provisioners in `scripts/setup/`), and finally deploys Rook-Ceph from the
master once every node has joined (`scripts/rook/`). Host-side tools live in
`scripts/helpers/`, and the Ceph manifests in `manifests/rook/`.

[`CLAUDE.md`](CLAUDE.md) describes the internals in more detail: the
configuration flow, provisioning order, networking and how files reach the
VMs.
