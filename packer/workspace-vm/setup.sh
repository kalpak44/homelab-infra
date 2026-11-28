#!/usr/bin/env bash
# Runs once on the build server; everything it leaves behind is in every workspace VM.
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive

# The build server's own first boot may still hold the apt lock.
cloud-init status --wait || true

apt-get update
apt-get -y -o Dpkg::Options::=--force-confold dist-upgrade
apt-get install -y ca-certificates curl unattended-upgrades nftables

# Docker's own repository rather than Ubuntu's docker.io, which lags and has no compose v2.
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable" \
  > /etc/apt/sources.list.d/docker.list
apt-get update
# The rootless extras, uidmap and slirp4netns run the agent's own Docker below.
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
  docker-ce-rootless-extras uidmap slirp4netns

# live-restore keeps containers running while an unattended upgrade restarts the daemon,
# and the local log driver rotates, so a chatty app cannot fill the disk.
cat > /etc/docker/daemon.json <<'JSON'
{
  "log-driver": "local",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "live-restore": true,
  "no-new-privileges": true
}
JSON
systemctl enable docker.service containerd.service
systemctl restart docker.service

# A VM lives for weeks between snapshot builds, so security fixes and Docker updates
# install on the VM itself.
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'CONF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
CONF
cat > /etc/apt/apt.conf.d/51workspace-docker <<'CONF'
Unattended-Upgrade::Allowed-Origins:: "Docker:${distro_codename}";
CONF

# Fails the build, and so keeps the old snapshot in use, if Docker cannot run a container.
docker run --rm hello-world
docker image rm hello-world
docker compose version

# The harness runs as uid 1000 with this home mounted at the same path, so a bind mount the
# agent asks its Docker for names the same files inside and outside the harness.
useradd --uid 1000 --user-group --create-home --home-dir /home/workspace --shell /usr/sbin/nologin workspace
chmod 0700 /home/workspace
grep -q '^workspace:' /etc/subuid || echo 'workspace:100000:65536' >> /etc/subuid
grep -q '^workspace:' /etc/subgid || echo 'workspace:100000:65536' >> /etc/subgid
# Ubuntu's AppArmor refuses unprivileged user namespaces, which rootless Docker is built on.
if [ ! -e /etc/apparmor.d/usr.bin.rootlesskit ]; then
  cat > /etc/apparmor.d/usr.bin.rootlesskit <<'PROFILE'
abi <abi/4.0>,
include <tunables/global>

/usr/bin/rootlesskit flags=(unconfined) {
  userns,

  include if exists <local/usr.bin.rootlesskit>
}
PROFILE
  apparmor_parser -r /etc/apparmor.d/usr.bin.rootlesskit
fi
# Rootless Docker binds published ports as the workspace user, which the kernel otherwise
# keeps below 1024, so a site could not publish 80 and 443.
echo 'net.ipv4.ip_unprivileged_port_start=0' > /etc/sysctl.d/60-workspace-ports.conf
sysctl -p /etc/sysctl.d/60-workspace-ports.conf
# The agent's Docker: rootless, as the workspace user, so what it runs can never reach the
# system daemon the supervisor holds. A user unit under a lingering user manager, because
# rootless containers need the cgroup a user session delegates. Its images live outside the
# home, so a backup of the home never carries them.
install -d -m 0700 -o workspace -g workspace /var/lib/workspace-docker
echo 'd /run/workspace-docker 0700 workspace workspace -' > /etc/tmpfiles.d/workspace-docker.conf
systemd-tmpfiles --create /etc/tmpfiles.d/workspace-docker.conf
cat > /etc/systemd/user/workspace-docker.service <<'UNIT'
[Unit]
Description=Docker for the workspace's agent (rootless)
ConditionUser=workspace

[Service]
Environment=PATH=/usr/bin:/usr/sbin:/bin:/sbin
ExecStart=/usr/bin/dockerd-rootless.sh --data-root /var/lib/workspace-docker/data \
  --host unix:///run/workspace-docker/docker.sock
Delegate=yes
KillMode=mixed
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
UNIT
systemctl --global enable workspace-docker.service
loginctl enable-linger workspace
timeout 60 sh -c 'until [ -S /run/user/1000/bus ]; do sleep 1; done'
systemctl --user -M workspace@ daemon-reload
systemctl --user -M workspace@ start workspace-docker.service
timeout 60 sh -c 'until [ -S /run/workspace-docker/docker.sock ]; do sleep 1; done' || {
  journalctl --user-unit workspace-docker --no-pager; exit 1; }
# Fails the build if the agent's Docker cannot run a container either.
sudo -u workspace DOCKER_HOST=unix:///run/workspace-docker/docker.sock docker run --rm hello-world
# Fails the build if it cannot publish a port below 1024.
sudo -u workspace DOCKER_HOST=unix:///run/workspace-docker/docker.sock \
  docker run --rm -p 80:8080 hello-world
sudo -u workspace DOCKER_HOST=unix:///run/workspace-docker/docker.sock docker image rm hello-world
systemctl --user -M workspace@ stop workspace-docker.service

# Install the stable watchdog and native supervisor from an operator-pinned image.
# Registry content is verified by its digest; no mutable tag is accepted here.
: "${SUPERVISOR_IMAGE:?Set a supervisor image pinned by sha256 digest}"
[[ "$SUPERVISOR_IMAGE" =~ ^ghcr\.io/kalpak44/workspaced-ai-supervisor@sha256:[a-f0-9]{64}$ ]] || exit 1
docker pull "$SUPERVISOR_IMAGE"
container=$(docker create "$SUPERVISOR_IMAGE")
docker cp "$container:/supervisor" /tmp/workspaced-supervisor
docker cp "$container:/bootstrap.sh" /tmp/workspaced-supervisor-bootstrap.sh
docker rm "$container"
chmod 0700 /tmp/workspaced-supervisor
version=$(/tmp/workspaced-supervisor --version)
checksum=$(sha256sum /tmp/workspaced-supervisor | cut -d ' ' -f1)
sh /tmp/workspaced-supervisor-bootstrap.sh /tmp/workspaced-supervisor "$version" "$checksum" --image
rm /tmp/workspaced-supervisor /tmp/workspaced-supervisor-bootstrap.sh

# The VM filters inbound traffic itself, with the rules the supervisor writes from each
# heartbeat; the shared Cloud Firewall in front of it lets everything in. Loaded before
# the network comes up, so nothing is reachable before the rules say so, and the rules
# written last apply again on every boot. Only this table, never `flush ruleset`, which
# would drop the rules Docker keeps.
cat > /etc/nftables.conf <<'NFT'
#!/usr/sbin/nft -f
table inet workspaced
delete table inet workspaced
table inet workspaced {
  chain input {
    type filter hook input priority filter; policy drop;
    # Existing inbound sessions must still match the current port rules.
    ct state established,related ct direction reply accept
    ct state invalid drop
    iif lo accept
    # IPv6 finds neither its neighbours nor its route without these.
    icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert, nd-router-solicit, nd-router-advert } accept
    # Hetzner hands out the IPv4 address over DHCP.
    udp sport 67 udp dport 68 accept
    include "/var/lib/workspaced/firewall.d/*.nft"
  }
}
NFT
# A file nft refuses changes nothing: the table is replaced in one transaction or not
# at all.
cat > /etc/systemd/system/workspaced-firewall.service <<'UNIT'
[Unit]
Description=Apply the workspace's firewall rules
After=nftables.service

[Service]
Type=oneshot
ExecStart=/usr/sbin/nft -f /etc/nftables.conf
UNIT
cat > /etc/systemd/system/workspaced-firewall.path <<'UNIT'
[Unit]
Description=Watch for new workspace firewall rules

[Path]
PathChanged=/var/lib/workspaced/firewall.d

[Install]
WantedBy=multi-user.target
UNIT
# Checked rather than loaded: the drop policy would cut Packer's connection.
echo 'ip saddr { 0.0.0.0/0 } tcp dport 443 accept' > /var/lib/workspaced/firewall.d/rules.nft
nft -c -f /etc/nftables.conf
rm /var/lib/workspaced/firewall.d/rules.nft
nft -c -f /etc/nftables.conf
systemctl enable nftables.service workspaced-firewall.path

# Off, so a firewall rule can only ever open ports the workspace itself publishes. Masked
# rather than removed: Packer is connected through it until the build server shuts down.
systemctl mask ssh.service ssh.socket
rm -f /root/.ssh/authorized_keys /etc/ssh/ssh_host_*

# Every VM must boot as a new instance: its own machine id, and cloud-init running again.
cloud-init clean --logs --machine-id
apt-get clean
rm -rf /var/lib/apt/lists/*
journalctl --rotate
journalctl --vacuum-time=1s
