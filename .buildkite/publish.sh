#!/usr/bin/env bash
set -euo pipefail

case "${1:-}" in
  namespace-runtime) images=(namespace-runtime) ;;
  '') images=(base e2b-runtime) ;;
  *) echo "Unknown image selection: $1" >&2; exit 2 ;;
esac

registry=packages.buildkite.com/buildkite/byoc
tag="lab-${BUILDKITE_COMMIT}"
mkdir -p artifacts
export DOCKER_CONFIG
DOCKER_CONFIG=$(mktemp -d)
trap 'rm -rf "$DOCKER_CONFIG"' EXIT

for image in "${images[@]}"; do
  dockerfile="$image/Dockerfile"
  ref="$registry/$image:$tag"
  latest_ref="$registry/$image:latest"
  tags=(--tag "$ref")
  if [[ "$image" != namespace-runtime ]]; then
    tags+=(--tag "$latest_ref")
  fi

  echo "--- Build $image"
  docker buildx build --platform linux/amd64 --provenance=false --load \
    --build-arg "SOURCE_REVISION=$BUILDKITE_COMMIT" \
    "${tags[@]}" --file "$dockerfile" .

  docker run --rm --entrypoint sha256sum "$ref" /etc/buildkite/byoc-image \
    > "artifacts/$image-marker.sha256"
  docker run --rm --entrypoint cat "$ref" /etc/buildkite/byoc-image \
    > "artifacts/$image-marker.txt"
  if [[ "$image" != base ]]; then
    docker run --rm --entrypoint bash "$ref" -ec \
      'test -x /bin/start; test -x /bin/ready; bash -n /bin/start /bin/ready; sha256sum -c /etc/buildkite/agent.sha256'
    docker run --rm --entrypoint buildkite-agent "$ref" start --help \
      > artifacts/docker-executor-help.txt
    grep -F -- --executor-docker-image artifacts/docker-executor-help.txt
    docker run --rm --entrypoint cat "$ref" /etc/buildkite/agent.sha256 \
      > artifacts/agent.sha256
  else
    docker run --rm --entrypoint bash "$ref" -ec \
      'if command -v buildkite-agent; then exit 1; fi; node --version; git lfs version; aws --version; docker compose version; docker buildx version' \
      > artifacts/base-tools.txt
  fi

  echo "--- Publish $image with short-lived OIDC"
  buildkite-agent oidc request-token \
    --audience "https://$registry" --lifetime 300 \
    | docker login "$registry" --username buildkite --password-stdin
  push_log="artifacts/$image-push.log"
  docker push "$ref" | tee "$push_log"
  if [[ "$image" != namespace-runtime ]]; then
    docker push "$latest_ref"
  fi
  digest=$(awk -v tag="$tag:" '$1 == tag && $2 == "digest:" { print $3 }' "$push_log")
  if [[ ! "$digest" =~ ^sha256:[a-f0-9]{64}$ ]]; then
    echo "Missing manifest digest for $ref" >&2
    exit 1
  fi
  digest_ref="$registry/$image@$digest"
  jq -n --arg image "$image" --arg reference "$digest_ref" \
    --arg source_revision "$BUILDKITE_COMMIT" \
    --arg marker_path /etc/buildkite/byoc-image \
    --arg marker_sha256 "$(cut -d ' ' -f1 "artifacts/$image-marker.sha256")" \
    '{image:$image,reference:$reference,source_revision:$source_revision,platform:"linux/amd64",marker_path:$marker_path,marker_sha256:$marker_sha256}' \
    > "artifacts/$image.json"
  cat "artifacts/$image.json"
done
