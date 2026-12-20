# Single source of truth for cluster settings.
#
# Defaults come from config.yaml.example; config.yaml only needs the keys you
# want to override. Used two ways:
#   - Vagrantfile:   require_relative 'scripts/helpers/config'  -> Settings
#   - shell helpers: eval "$(ruby scripts/helpers/config.rb)"   -> env vars
#     (or simply: source scripts/helpers/config.sh)

require 'yaml'
require 'shellwords'

module Settings
  ROOT = File.expand_path('../..', __dir__)

  def self.deep_merge(base, over)
    base.merge(over || {}) do |_, a, b|
      a.is_a?(Hash) && b.is_a?(Hash) ? deep_merge(a, b) : b
    end
  end

  user_file = File.join(ROOT, 'config.yaml')
  CFG = deep_merge(
    YAML.load_file(File.join(ROOT, 'config.yaml.example')),
    File.exist?(user_file) ? YAML.load_file(user_file) : {}
  )

  def self.get(*keys)
    CFG.dig(*keys)
  end

  CLUSTER_NAME = get('cluster', 'name')
  NODE_COUNT   = get('vm', 'count')
  DISK_COUNT   = get('disks', 'count')
  STACK        = get('network', 'stack')
  abort "ERROR: network.stack must be ipv4, ipv6 or dual (got '#{STACK}')" unless %w[ipv4 ipv6 dual].include?(STACK)
  abort "ERROR: rook.osd_mode must be host or pvc" unless %w[host pvc].include?(get('rook', 'osd_mode'))

  V4 = STACK != 'ipv6' # cluster uses IPv4
  V6 = STACK != 'ipv4' # cluster uses IPv6

  def self.node_name(i)
    i.zero? ? "#{CLUSTER_NAME}-master" : "#{CLUSTER_NAME}-worker#{i}"
  end

  # master = base, workers = base+1, base+2, ...
  def self.node_ip(i)
    prefix, _, last = get('network', 'base_ip').rpartition('.')
    "#{prefix}.#{last.to_i + i}"
  end

  def self.node_ip_v6(i)
    prefix, _, last = get('network', 'base_ip_v6').rpartition(':')
    "#{prefix}:#{(last.to_i(16) + i).to_s(16)}"
  end

  # "10.244.0.0/16", "fd00::/48" or both, depending on the stack
  def self.by_stack(kind)
    [(get('network', "#{kind}_v4") if V4), (get('network', "#{kind}_v6") if V6)].compact
  end

  def self.etc_hosts
    (0...NODE_COUNT).flat_map do |i|
      ["#{node_ip(i)}  #{node_name(i)}", ("#{node_ip_v6(i)}  #{node_name(i)}-v6" if V6)].compact
    end.join("\n")
  end

  def self.memory_mb
    m = get('vm', 'memory').to_s
    m.upcase.end_with?('G') ? (m.to_f * 1024).to_i : m.to_i
  end

  # Cluster-wide settings, as env vars for every script (host side and in the VMs).
  def self.env
    {
      'CLUSTER_NAME'      => CLUSTER_NAME,
      'NODES'             => (0...NODE_COUNT).map { |i| node_name(i) }.join(' '),
      'NODE_COUNT'        => NODE_COUNT,
      'K8S_VERSION'       => get('cluster', 'kubernetes_version'),
      'CNI'               => get('cluster', 'cni'),
      'CALICO_VERSION'    => get('cluster', 'calico_version'),
      'STACK'             => STACK,
      'POD_CIDRS'         => by_stack('pod_cidr').join(' '),
      'POD_NETWORK_CIDR'  => by_stack('pod_cidr').join(','),
      'SERVICE_CIDR'      => by_stack('service_cidr').join(','),
      'MASTER_IP'         => node_ip(0),
      # API server address: IPv6 only on a single-stack IPv6 cluster
      'API_IP'            => V4 ? node_ip(0) : node_ip_v6(0),
      'API_ENDPOINT'      => V4 ? "#{node_ip(0)}:6443" : "[#{node_ip_v6(0)}]:6443",
      'ETC_HOSTS'         => etc_hosts,
      'DISK_COUNT'        => DISK_COUNT,
      'DISK_SIZE'         => get('disks', 'size'),
      # Ceph daemons bind to one family; on dual-stack they stay on IPv4
      'CEPH_IP_FAMILY'    => V4 ? 'IPv4' : 'IPv6',
      'OSD_MODE'          => get('rook', 'osd_mode'),
      'ROOK_OPERATOR_IMG' => get('rook', 'operator_image'),
      'CEPH_IMAGE'        => get('rook', 'ceph_image'),
      'OBJECT_STORE'      => get('rook', 'object_store'),
      'TOOLBOX'           => get('rook', 'toolbox'),
      'ENCRYPTED_OSDS'    => get('rook', 'encrypted_osds'),
      'OSDS_PER_DEVICE'   => get('rook', 'osds_per_device'),
      'CUSTOM_BUILD'      => get('rook', 'custom_build'),
      'CUSTOM_IMAGE_TAG'  => get('rook', 'custom_image_tag'),
      'MONITORING'        => get('monitoring', 'enabled'),
      'KUBECONFIG'        => '/etc/kubernetes/admin.conf'
    }.transform_values(&:to_s)
  end

  # Per-node additions for the Vagrant provisioners.
  def self.node_env(i)
    ips = [(node_ip(i) if V4), (node_ip_v6(i) if V6)].compact
    env.merge(
      'NODE_NAME'       => node_name(i),
      'NODE_IP'         => node_ip(i),             # always set: inter-node vmnet address
      'NODE_IP_V6'      => V6 ? node_ip_v6(i) : '',
      'KUBELET_NODE_IP' => ips.join(',')
    )
  end

  # Host-only settings (never needed inside the VMs).
  def self.host_env
    env.reject { |k, _| k == 'KUBECONFIG' }.merge(
      'PROJECT_DIR'       => ROOT,
      'DISK_DIR'          => File.join(ROOT, 'disks'),
      'ROOK_SOURCE_DIR'   => File.expand_path(get('rook', 'rook_source_dir').to_s),
      'CONTAINER_RUNTIME' => get('rook', 'container_runtime').to_s
    )
  end

  def self.to_shell(hash)
    hash.map { |k, v| "export #{k}=#{Shellwords.escape(v)}" }.join("\n")
  end
end

puts Settings.to_shell(Settings.host_env) if __FILE__ == $PROGRAM_NAME
