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
| `smol-runtime/Dockerfile` | `smol-runtime` | Smol Machines guest with Docker Engine and a pinned published Linux agent |
| `fly-runtime/Dockerfile` | `fly-runtime` | Unpublished Fly Machine candidate with its own Docker daemon |
| `base/Dockerfile` | `base` | Hosted-toolset-derived job container with Docker client tools, without the agent |

The publisher builds the base first, then the provider runtimes. It pushes
`lab-${BUILDKITE_COMMIT}` and `latest` for each image. For reproducible qualification,
use the immutable reference in the build's `artifacts/<image>.json`, which records the source
revision, platform, and SHA-256 of `/etc/buildkite/byoc-image`.
The build also records each runtime's host agent binary hash and experimental command help.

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

Smol Machines imports `smol-runtime` as the guest image, not the job image.
The image starts Docker without systemd, using `/storage/docker` on Smol Cloud's
ext4 disk. For local `smolvm`, attach guest volumes at `/var/lib/docker` and
`/var/lib/containerd`. Startup refuses to use the guest root filesystem or a
host Docker socket. `/bin/ready` checks the guest Docker daemon before the
agent starts. Use a `docker save` archive if local native registry import fails.

The experimental agent uses `start --experiment docker-executor --executor docker`
with the shared base as `--executor-docker-image`. The server resolves
step, pipeline, queue, then default image into the typed Agent API `image` field;
`BUILDKITE_IMAGE` cannot select it. The job image supplies its shell, Git and CA
certificates. For Smol, Buildkite mounts the guest's Docker CLI and Compose
plugin read-only into the selected job image. Compose services run as sibling
containers on the guest's Docker daemon. The registered agent stays outside
the job container. Docker socket access defaults on and grants VM control, so each VM
must run one job and be destroyed after it. At the pinned agent revision,
blocking signature verification rejects per-job images because image selection
is not yet covered by the signed-step protocol.

The Fly candidate reuses the same immutable agent/tool image, with separate boot
scripts because Fly supplies its own init rather than systemd. `/bin/start`
starts a Unix-socket-only Docker daemon with overlay2 storage, cgroupfs, legacy
iptables, and MTU 1400. `/bin/ready` waits for Docker and pulls the shared base.
With no arguments startup prepares the runtime without registering an agent;
otherwise it runs the supplied host-agent command and preserves its exit status.
The wrapper stops both processes on exit or signal, and fails if Docker exits
first. Storage is disposable Machine rootfs, with no volume or shared cache.
The Fly candidate is excluded from the publisher. Its kernel, storage capacity,
networking, and full job lifecycle still require qualification on real Fly.

These are lab candidates. Unchanged Node.js and real Compose acceptance against
each published VM digest are required; local tests and an older import-only
image do not qualify a new release. Do not route customer or production jobs to
these lab images.
