# syntax=docker/dockerfile:1
FROM golang:1.27.3-bookworm@sha256:dc0963f32053e4bc451d24d87e3892d42d01021b61f093e98eb95c0352bb84b0 AS agent

ARG AGENT_REVISION=6592e5808206fd1eae39ee764e9a137d6e78f051
WORKDIR /src/agent
RUN git init . \
    && git remote add origin https://github.com/buildkite/agent.git \
    && git fetch --depth=1 origin "$AGENT_REVISION" \
    && git checkout --detach FETCH_HEAD \
    && test "$(git rev-parse HEAD)" = "$AGENT_REVISION" \
    && scripts/build-binary.sh linux amd64 "byoc-lab-${AGENT_REVISION}" \
    && strip -o /usr/bin/buildkite-agent pkg/buildkite-agent-linux-amd64 \
    && buildkite-agent start --help | grep -F -- --executor-docker-image

WORKDIR /rootfs
RUN mkdir -p usr/bin etc/buildkite etc/ssl/certs buildkite/builds buildkite/job-context/sockets \
    && mkdir -m 1777 tmp \
    && ln -s usr/bin bin \
    && cp /usr/bin/buildkite-agent usr/bin/ \
    && ln -s buildkite-agent usr/bin/start \
    && cp /etc/ssl/certs/ca-certificates.crt etc/ssl/certs/ \
    && grep '^root:' /etc/passwd > etc/passwd \
    && grep '^root:' /etc/group > etc/group \
    && sha256sum /usr/bin/buildkite-agent > etc/buildkite/agent.sha256

ARG SOURCE_REVISION
RUN printf 'image=runtime\nsource_revision=%s\nagent_revision=%s\nqualification=lab-only\n' \
       "$SOURCE_REVISION" "$AGENT_REVISION" > /byoc-image

FROM scratch AS runtime

ARG SOURCE_REVISION
ARG AGENT_REVISION=6592e5808206fd1eae39ee764e9a137d6e78f051
LABEL org.opencontainers.image.source="https://github.com/buildkite/byoc-images" \
      org.opencontainers.image.revision="$SOURCE_REVISION" \
      com.buildkite.byoc.agent-revision="$AGENT_REVISION" \
      com.buildkite.byoc.qualification="lab-only"

COPY --from=agent /rootfs/ /
COPY --from=agent /byoc-image /etc/buildkite/byoc-image
CMD ["/bin/start", "start"]

FROM ubuntu:24.04@sha256:562111b88caa79c71391c0c4d3c2114a7d5c35915c20561fd893cb1e07929e6b AS engine
RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends curl docker.io iptables sudo e2fsprogs \
    && rm -rf /var/lib/apt/lists/* \
    && rm -f /usr/bin/containerd-stress /usr/bin/ctr /usr/bin/docker \
    && mkdir -p /etc/buildkite \
    && dpkg-query -W > /etc/buildkite/packages.txt

FROM runtime AS runtime-docker
COPY --from=engine / /
COPY --chmod=755 runtime/bin/ /usr/bin/
RUN sed -i 's/^image=runtime$/image=runtime-docker/' /etc/buildkite/byoc-image \
    && sha256sum -c /etc/buildkite/agent.sha256 && dockerd --version
CMD ["/bin/boot"]
