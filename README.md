# byoc-images
Lab-only BYOC microVM and agent-free base container images; not for production or customer defaults

Buildkite Pipelines builds and publishes Linux amd64 images to the public
`packages.buildkite.com/buildkite/byoc` OCI registry. Only the webhook-triggered
`main` publish job can write, using short-lived OIDC. There is no Namespace
deployment trigger or GitHub Actions publisher.

| Input | Image | Purpose |
| --- | --- | --- |
| `e2b-runtime/Dockerfile` | `e2b-runtime` | E2B import/boot fixture with Docker Engine and a source-pinned experimental host agent |
| `namespace-runtime/Dockerfile` | `namespace-runtime` | Namespace host-agent container using the provider's Docker proxy |
| `base/Dockerfile` | `base` | Hosted-toolset-derived job container with Docker client tools, without the agent |

Flagged development consumers follow `e2b-runtime:latest` and `base:latest`.
The pipeline currently selects only `namespace-runtime`, publishing its `lab-${BUILDKITE_COMMIT}`
tag without building or moving any other tag. The publisher's original no-argument mode updates the
base first, then the E2B runtime. For reproducible qualification, use the immutable image reference in
the build's `artifacts/namespace-runtime.json` (or `artifacts/e2b-runtime.json` and `artifacts/base.json`
from earlier builds). Each records the source revision, platform and SHA-256 of `/etc/buildkite/byoc-image`.
The build also records the host agent binary hash and experimental command help.

The host agent supplies its own binary read-only at `/buildkite-agent/bin/buildkite-agent` in the job container.
No agent is registered at build time and no job/provider credentials are baked into the images.
E2B template preparation calls image-owned `/bin/start` and `/bin/ready`.
They start the uncredentialed Docker service idempotently with `systemctl start docker.service`,
check `docker info`, and pull `base:latest` before capturing warm state. E2B already starts system services;
launching a second `dockerd` conflicts with the running daemon. Preparation must
not start a registered agent.

Namespace injects its Docker proxy into the host-agent container with `dockerSockPath: /var/run/docker.sock`.
The executor requires the proxy to launch sibling containers with container-aware bind mounts. The runtime
does not include `dockerd` or use systemd. `/bin/start` runs `/bin/ready`, which checks the proxy and
pulls `base:latest`. With no arguments startup only prepares the runtime; with agent arguments it then
execs the pinned agent. Invoke `start` with `--executor-docker-mount-socket=false` so the job itself
does not receive the proxy socket. The agent binary is copied and checksum-verified from the immutable
E2B runtime build for agent revision `6592e5808206fd1eae39ee764e9a137d6e78f051`; its boot scripts are not copied.
Pin the digest from the Namespace publish job in Rails for dev. Do not ship the Rails integration
until it passes qualification on real Namespace.

The experimental agent uses `start --experiment docker-executor --executor docker`
with the shared base as `--executor-docker-image`. The server resolves
step, pipeline, queue, then default image into the typed Agent API `image` field;
`BUILDKITE_IMAGE` cannot select it. The job image supplies its shell, Git, CA
certificates and any Docker CLI/plugins it needs. The registered agent stays
outside. Docker socket access defaults on and grants VM control, so each VM
must run one job and be destroyed after it. At the pinned agent revision,
blocking signature verification rejects per-job images because image selection
is not yet covered by the signed-step protocol.

These are lab candidates. Unchanged Node.js and real Compose acceptance against
each published VM digest are required; local tests and an older import-only
image do not qualify a new release. Do not route customer or production jobs to
these lab images.
