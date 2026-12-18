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
sudo -n chmod 0755 /bin/start /bin/ready
/bin/start
/bin/ready
