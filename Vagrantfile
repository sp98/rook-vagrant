# -*- mode: ruby -*-
# vi: set ft=ruby :

require 'fileutils'
require 'securerandom'
require_relative 'scripts/helpers/config'

ENV['VAGRANT_DEFAULT_PROVIDER'] = 'qemu'

S        = Settings
DISK_DIR = File.join(__dir__, 'disks')

# Fixed kubeadm bootstrap token so workers can join without talking to the
# master first. Generated once per checkout; dev-only, never expires.
token_file = File.join(__dir__, 'tmp', 'join-token')
unless File.exist?(token_file)
  FileUtils.mkdir_p(File.dirname(token_file))
  File.write(token_file, "#{SecureRandom.hex(3)}.#{SecureRandom.hex(8)}")
end
JOIN_TOKEN = File.read(token_file).strip

# vagrant-qemu looks for the UEFI variable store as edk2-arm-vars.fd, but
# newer QEMU ships it as edk2-aarch64-vars.fd. If the old name is missing,
# give the plugin a private firmware dir with the file under the name it wants.
QEMU_SHARE = File.join(ENV['HOMEBREW_PREFIX'] || '/opt/homebrew', 'share', 'qemu')
FIRMWARE_DIR =
  if File.exist?(File.join(QEMU_SHARE, 'edk2-arm-vars.fd'))
    QEMU_SHARE
  else
    dir = File.join(__dir__, 'tmp', 'firmware')
    FileUtils.mkdir_p(dir)
    FileUtils.cp(File.join(QEMU_SHARE, 'edk2-aarch64-code.fd'), dir)
    FileUtils.cp(File.join(QEMU_SHARE, 'edk2-aarch64-vars.fd'), File.join(dir, 'edk2-arm-vars.fd'))
    dir
  end

Vagrant.configure("2") do |config|
  config.vm.box = S.get('vm', 'box')

  # vagrant-qemu has no shared folders; the project is rsynced to /vagrant at boot.
  config.vm.synced_folder ".", "/vagrant", type: "rsync",
    rsync__exclude: [".git/", "disks/", "tmp/", "*.qcow2"]

  S::NODE_COUNT.times do |i|
    name      = S.node_name(i)
    is_master = i.zero?

    config.vm.define name, primary: is_master do |node|
      node.vm.hostname = name

      node.vm.provider "qemu" do |qe|
        qe.machine  = "virt,accel=hvf,highmem=on"
        qe.cpu      = "host"
        qe.smp      = S.get('vm', 'cpus').to_s
        qe.memory   = S.memory_mb.to_s
        qe.ssh_port = 50022 + i
        qe.qemu_dir = FIRMWARE_DIR
        # Wrapper runs QEMU under socket_vmnet_client, which hands it the vmnet socket as fd 3
        qe.qemu_bin = File.join(__dir__, 'scripts', 'helpers', 'qemu-vmnet-wrapper.sh')

        args = [
          # QMP socket for live disk resize (make expand-osd)
          "-qmp", "unix:#{File.join(DISK_DIR, "#{name}-qmp.sock")},server,nowait",
          # Second NIC on vmnet for inter-node traffic. Needs an explicit MAC:
          # QEMU's default is the same on every VM, which makes vmnet deliver
          # duplicate packets and cripples the inter-node network.
          "-device", format("virtio-net-pci,netdev=vmnet0,mac=52:54:00:69:00:%02x", i + 1),
          "-netdev", "socket,id=vmnet0,fd=3"
        ]
        # OSD disks: /dev/disk/by-id/virtio-OSD<N> in the guest (vdX letters vary)
        S::DISK_COUNT.times do |d|
          args += [
            "-drive", "file=#{File.join(DISK_DIR, "#{name}-osd#{d}.qcow2")},format=qcow2,if=none,id=osd#{d}",
            "-device", "virtio-blk-pci,drive=osd#{d},serial=OSD#{d}"
          ]
        end
        qe.extra_qemu_args = args
      end

      env = S.node_env(i).merge('JOIN_TOKEN' => JOIN_TOKEN)
      provision = lambda do |step, script|
        node.vm.provision step, type: "shell", path: script, env: env
      end

      provision.call "prerequisites", "scripts/setup/00-prerequisites.sh"
      provision.call "containerd",    "scripts/setup/01-containerd.sh"
      provision.call "kubeadm",       "scripts/setup/02-kubeadm.sh"

      # Import the image tarballs from images/ (Ceph and Calico, pre-pulled by 'make up')
      node.vm.provision "load-images", type: "shell", inline: <<-SHELL
        for t in /vagrant/images/*.tar; do
          if [ -e "$t" ]; then
            echo "Importing $(basename "$t")..."
            ctr -n k8s.io images import "$t" >/dev/null || echo "WARNING: failed to import $t"
          fi
        done
      SHELL

      if is_master
        # Settings for the Rook scripts, which run later via 'make up' (not as
        # provisioners). Rewritten on every 'vagrant up/provision' so config.yaml
        # changes reach the VM.
        node.vm.provision "rook-env", type: "shell", run: "always", inline:
          "cat > /root/rook-env.sh <<'ROOK_ENV_EOF'\n#{S.to_shell(S.env)}\nROOK_ENV_EOF\nchmod 600 /root/rook-env.sh\n"
        provision.call "master-init", "scripts/setup/03-master-init.sh"
      else
        provision.call "worker-join", "scripts/setup/04-worker-join.sh"
      end

      # Rook-Ceph is deployed after ALL nodes have joined: 'make up' runs
      # scripts/setup/05-post-provision.sh on the master.
    end
  end
end
