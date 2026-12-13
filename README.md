# byoc-images
Lab-only BYOC microVM and agent-free base container images; not for production or customer defaults

Buildkite Pipelines builds and publishes Linux amd64 images to the public
`packages.buildkite.com/buildkite/byoc` OCI registry. Only the webhook-triggered
`main` publish job can write, using short-lived OIDC. There is no Namespace
deployment trigger or GitHub Actions publisher.

| Input | Image | Purpose |
| --- | --- | --- |
| `runtime/Dockerfile --target runtime` | `runtime` | Static host agent for a provider-managed Docker socket |
| `runtime/Dockerfile --target runtime-docker` | `runtime-docker` | The same agent layers plus Docker Engine for an isolated guest |
| `base/Dockerfile` | `base` | Hosted-toolset-derived job container with Docker client tools, without the agent |

The publisher validates `base` without pushing it, then pushes `runtime` and
`runtime-docker` with `lab-${BUILDKITE_COMMIT}` tags only. It leaves `latest`
unchanged. For reproducible qualification,
use the immutable reference in the build's `artifacts/<image>.json`, which records the source
revision, platform, and SHA-256 of `/etc/buildkite/byoc-image`.
The build also records each runtime's host agent binary hash and experimental command help.

The host agent supplies its own binary read-only at `/buildkite-agent/bin/buildkite-agent` in the job container.
No agent is registered at build time and no job/provider credentials are baked into the images.
Both Linux images run `/bin/start start <agent args>` with job-scoped credentials. Neither pulls
a job image before acquisition. Choose the runtime based on who supplies the Docker daemon.

`runtime` runs the agent directly. Namespace supplies a Docker API socket
(`dockerSockPath: /var/run/docker.sock`) with container-aware bind mounts for sibling containers.
With an ordinary mounted host socket, build, context, plugin, and agent executable paths must exist
at the same absolute paths on the Docker host: the executor bind-mounts its own executable into jobs.

`runtime-docker` waits for a guest daemon or starts and supervises one alongside the agent.
The supervisor propagates the agent exit status, stops Docker on exit and fails if Docker dies.

- Fly and WarpBuild Linux launch the job directly. WarpBuild uses a privileged container with a
  volume at `/var/lib/docker`. On an overlay root, Fly uses a disposable ext4 loop mount for overlay2.
- TensorLake and Smol boot the image's default `/bin/boot` command before launching the job.
  Smol sets `DOCKER_STORAGE_MOUNT=/storage` to require an ext4 disk there or dedicated volumes
  at both `/var/lib/docker` and `/var/lib/containerd`.
- E2B prepares templates with `/bin/prepare` and `/bin/ready` without job credentials. Preparation
  uses the Docker service on systemd guests. Readiness checks the Docker API without pulling images.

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
certificates, plus any SSH tools needed for checkout. Jobs using Compose must include
the Docker CLI and Compose plugin in their image, as `base` does. Compose services run as sibling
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
