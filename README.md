# byoc-images
Lab-only BYOC microVM and agent-free base container images; not for production or customer defaults

Buildkite Pipelines builds and publishes Linux amd64 images to the public
`packages.buildkite.com/buildkite/byoc` OCI registry. Only the webhook-triggered
`main` publish job can write, using short-lived OIDC. There is no Namespace
deployment trigger or GitHub Actions publisher.

| Input | Image | Purpose |
| --- | --- | --- |
| `runtime/Dockerfile` | `runtime` | Shared Linux runtime with Docker Engine and a source-pinned experimental host agent |
| `namespace-runtime/Dockerfile` | `namespace-runtime` | Namespace host-agent container using the provider's Docker proxy |
| `smol-runtime/Dockerfile` | `smol-runtime` | Smol Machines guest with Docker Engine and a pinned published Linux agent |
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

Other providers can import `runtime` unchanged or build a thin derivative for their boot requirements.
Its default command starts Docker directly. `/bin/start` with agent arguments waits up to 30 seconds
for the existing Docker endpoint, pulls the default job image, then execs the baked agent without
starting another daemon. For example, `/bin/start start --config /dev/null --executor docker`.
For guests without systemd or an existing daemon, use `/bin/start --with-docker start <agent args>`.
This mode owns Docker, waits for the daemon without pulling `base:latest`, runs the agent, and preserves its exit status. When
`/var/lib/docker` is on overlay, such as a Fly Machine root filesystem, it first mounts an ext4 loop
file there so overlay2 works; the file is disposable root filesystem storage. Daemon
failure fails startup or the running agent. TERM interrupts readiness and stops the agent and Docker;
cleanup allows five seconds before killing their remaining process groups.
With an ordinary mounted host socket, build, context, plugin, and agent executable paths must exist
at the same absolute paths on the Docker host: the executor bind-mounts its own executable into jobs.
A provider must export the agent there or use a derivative that executes it from a shared mount.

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

WarpBuild supplies fixed guests. Linux runs the shared `runtime` as a privileged
container with `/bin/start --with-docker start <agent args>` and a Docker volume at
`/var/lib/docker`. The inner daemon owns job containers and Compose sidecars;
the host socket is not mounted into the runtime.
For native macOS, `warpbuild-runtime/build.sh OUTPUT_DIRECTORY` uses GNU tar to
build a reproducible ARM64 archive with a checksum-pinned published agent.
Its `bin/ready` verifies the agent and prepares directories; `bin/start start
<agent args>` runs it. With no arguments, `start` only prepares the runtime.
The `warpbuild-runtime-v1` GitHub release contains the macOS archive and
`SHA256SUMS`; it is separate from OCI publication. Changing bundle contents
requires a new release and updated consumer checksum pins.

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

Qualification is provider-specific. Unchanged Node.js and real Compose acceptance
against each published runtime digest are required; local tests and an older
import-only image do not qualify a new release. These remain lab candidates:
do not route customer or production jobs to these images. Deploying a
feature-flagged provider integration does not lift this workload restriction.

WarpBuild qualification passed on Linux 2x with shared runtime digest
`sha256:94f3c85f1add77efd84145a57287bd916c232e69e0bd05e422f4f24186407de4`:
Node.js 24 step-image selection, Ubuntu 24.04 pipeline-image selection with exact
exit status 37, and Compose plugin v5.18.0 with a checkout bind mount, HTTP sidecar
and named volume. The native macOS ARM64 6x bundle with SHA-256
`a16254e857de2b8cdf775f15e7568ecf62fb1ada3db00dffd765c3273a63fb59` also passed.
These were real vendor guests running Buildkite jobs; guest deletion was confirmed
after each case. This qualifies only internal lab jobs in the approval-gated
WarpBuild pilot, not customer or production workloads, other providers or larger
machine sizes.
