# syntax=docker/dockerfile:1
FROM packages.buildkite.com/buildkite/byoc/e2b-runtime@sha256:7bdcb3cba7b436e60ad89a48a56d875ae2e98ff479eb99b9eb59e82fdb8c191f AS tools

FROM ubuntu:24.04@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b

ARG SOURCE_REVISION
LABEL org.opencontainers.image.source="https://github.com/buildkite/byoc-images" \
      org.opencontainers.image.revision="$SOURCE_REVISION" \
      com.buildkite.byoc.agent-revision="6592e5808206fd1eae39ee764e9a137d6e78f051" \
      com.buildkite.byoc.qualification="lab-only"

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
       bash ca-certificates git openssh-client \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /etc/buildkite /buildkite/builds /buildkite/job-context/sockets \
    && printf 'image=namespace-runtime\nsource_revision=%s\nagent_revision=6592e5808206fd1eae39ee764e9a137d6e78f051\nqualification=lab-only\n' \
       "$SOURCE_REVISION" > /etc/buildkite/byoc-image

COPY --from=tools /usr/bin/docker /usr/bin/buildkite-agent /usr/bin/
COPY --from=tools /etc/buildkite/agent.sha256 /etc/buildkite/agent.sha256
COPY --chmod=755 namespace-runtime/bin/start namespace-runtime/bin/ready /usr/bin/
RUN sha256sum -c /etc/buildkite/agent.sha256 \
    && buildkite-agent start --help | grep -F -- --executor-docker-image

ENTRYPOINT ["/bin/start"]
