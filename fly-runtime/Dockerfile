# syntax=docker/dockerfile:1
FROM packages.buildkite.com/buildkite/byoc/e2b-runtime@sha256:7bdcb3cba7b436e60ad89a48a56d875ae2e98ff479eb99b9eb59e82fdb8c191f

ARG SOURCE_REVISION
LABEL org.opencontainers.image.source="https://github.com/buildkite/byoc-images" \
      org.opencontainers.image.revision="$SOURCE_REVISION" \
      com.buildkite.byoc.qualification="lab-only"

RUN update-alternatives --set iptables /usr/sbin/iptables-legacy \
    && update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy \
    && mkdir -p /buildkite/job-context/sockets \
    && printf 'image=fly-runtime\nsource_revision=%s\nagent_revision=6592e5808206fd1eae39ee764e9a137d6e78f051\nqualification=lab-only\n' \
       "$SOURCE_REVISION" > /etc/buildkite/byoc-image

COPY --chmod=755 fly-runtime/bin/start fly-runtime/bin/ready /usr/bin/
RUN sha256sum -c /etc/buildkite/agent.sha256 \
    && buildkite-agent start --help | grep -F -- --executor-docker-image \
    && dockerd --version && docker compose version && docker buildx version

ENTRYPOINT ["/bin/start"]
CMD []
