#!/usr/bin/env bash
# Blacksmith Machine Images build script for ubuntu24, amd64.
set -euo pipefail

runtime=packages.buildkite.com/buildkite/byoc/runtime@sha256:8b47db07456c2f15ea4780e58b35c3ddbc9edfb6a3bfa7965667b7144810c229
sudo -n systemctl enable --now docker.service
container=$(sudo -n docker create "$runtime")
sudo -n docker cp "$container:/usr/bin/buildkite-agent" /usr/bin/buildkite-agent
sudo -n docker cp "$container:/etc/buildkite" /etc/buildkite
sudo -n docker rm "$container"
sudo -n docker image rm "$runtime"
sha256sum -c /etc/buildkite/agent.sha256
sudo -n install -d -o "$(id -u)" -g "$(id -g)" -m 0755 /buildkite/builds /buildkite/job-context /buildkite/job-context/sockets

sudo -n tee /bin/start >/dev/null <<'START'
#!/bin/sh
exec sudo -n systemctl start docker.service
START
sudo -n tee /bin/ready >/dev/null <<'READY'
#!/bin/sh
set -eu
test -x /usr/bin/buildkite-agent
test -w /buildkite/builds
test -w /buildkite/job-context
test -w /buildkite/job-context/sockets
exec curl -fsS --max-time 5 --unix-socket /var/run/docker.sock http://localhost/_ping
READY
# Blacksmith snapshots only the boot disk. Its default Docker disk is ephemeral.
sudo -n tee /bin/prepare >/dev/null <<'PREPARE'
#!/bin/bash
set -euo pipefail
sudo -n mkdir -p /opt/buildkite/docker /etc/docker
sudo -n python3 - <<'PY'
import json
from pathlib import Path

config = Path('/etc/docker/daemon.json')
settings = json.loads(config.read_text()) if config.exists() else {}
settings['data-root'] = '/opt/buildkite/docker'
config.write_text(json.dumps(settings))
PY
sudo -n systemctl restart docker.service
/bin/ready
root=$(docker info --format '{{.DockerRootDir}}')
test "$root" = /opt/buildkite/docker
test "$(findmnt -n -T "$root" -o SOURCE)" = "$(findmnt -n -T / -o SOURCE)"
docker pull -- "$1"
sudo -n systemctl stop docker.service docker.socket
sync
PREPARE
sudo -n chmod 0755 /bin/start /bin/ready /bin/prepare
/bin/start
/bin/ready
