H := ./scripts/helpers
# The master is Vagrant's primary machine, so plain 'vagrant ssh -c' runs there.
ON_MASTER := vagrant ssh -c

.PHONY: help check up destroy halt resume status ssh kubeconfig ceph-status dashboard \
        expand-osd load-images build-rook-operator monitoring objectstore
.DEFAULT_GOAL := help

help:
	@echo "Rook-Ceph Vagrant Cluster (settings: config.yaml, defaults: config.yaml.example)"
	@echo ""
	@echo "  make check                 Verify host prerequisites"
	@echo "  make up                    Create and provision the cluster (safe to re-run)"
	@echo "  make destroy               Destroy VMs and delete OSD disks"
	@echo "  make halt / resume         Stop / start the VMs, keeping state"
	@echo "  make status                VM and Ceph status"
	@echo "  make ssh [NODE=<name>]     SSH into a node (default: master)"
	@echo "  make kubeconfig            Write ./kubeconfig for kubectl on the host"
	@echo "  make ceph-status           Ceph health, OSD status, OSD tree"
	@echo "  make dashboard             Ceph dashboard URL and credentials"
	@echo "  make expand-osd SIZE=+10G  Grow all OSD disks (live)"
	@echo "  make load-images           Import images/*.tar into all nodes"
	@echo "  make build-rook-operator [ROOK_SRC=<path>]  Build and deploy a custom operator"
	@echo "  make monitoring            Deploy Prometheus + Grafana"
	@echo "  make objectstore           Deploy a CephObjectStore (S3)"

check:
	@$(H)/check.sh

# Disks -> VMs + Kubernetes (Vagrant provisioners) -> Rook-Ceph (once all nodes joined)
up: check
	$(H)/create-disks.sh
	$(H)/pull-images.sh
	vagrant up --provider=qemu --no-parallel  # workers need the master up first
	vagrant rsync
	@eval "$$(ruby $(H)/config.rb)"; \
	 if [ "$$CUSTOM_BUILD" = "true" ]; then $(H)/build-rook-operator.sh --build-only; fi
	$(ON_MASTER) "sudo /vagrant/scripts/setup/05-post-provision.sh"

destroy:
	-vagrant destroy -f
	-pkill -f "qemu-system.*$(CURDIR)/disks/"
	rm -f disks/*.qcow2 disks/*.sock kubeconfig

halt:
	vagrant halt

resume:
	vagrant up --provider=qemu --no-parallel

status:
	@vagrant status
	-@$(H)/ceph-status.sh

ssh:
	vagrant ssh $(NODE)

kubeconfig:
	@$(ON_MASTER) "sudo cat /etc/kubernetes/admin.conf" > kubeconfig
	@echo "Run: export KUBECONFIG=$(CURDIR)/kubeconfig"

ceph-status:
	@$(H)/ceph-status.sh

dashboard:
	@$(H)/dashboard.sh

expand-osd:
	$(H)/expand-disks.sh $(SIZE)

load-images:
	$(H)/load-images.sh

# Source dir comes from rook.rook_source_dir unless ROOK_SRC is given
build-rook-operator:
	$(H)/build-rook-operator.sh $(ROOK_SRC)

monitoring:
	$(ON_MASTER) "sudo bash -c 'source /root/rook-env.sh && /vagrant/scripts/rook/13-deploy-monitoring.sh'"

objectstore:
	$(ON_MASTER) "sudo bash -c 'source /root/rook-env.sh && /vagrant/scripts/rook/12-deploy-objectstore.sh'"
