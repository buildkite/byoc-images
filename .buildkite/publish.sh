#!/usr/bin/env bash
set -euo pipefail

registry=packages.buildkite.com/buildkite/byoc
tag="lab-${BUILDKITE_COMMIT}"
mkdir -p artifacts
export DOCKER_CONFIG
DOCKER_CONFIG=$(mktemp -d)
trap 'rm -rf "$DOCKER_CONFIG"' EXIT

for image in base runtime runtime-docker; do
  build_options=(--file base/Dockerfile)
  if [[ "$image" != base ]]; then
    build_options=(--file runtime/Dockerfile --target "$image")
  fi
  ref="$registry/$image:$tag"

  echo "--- Build $image"
  docker buildx build --platform linux/amd64 --provenance=false --load \
    --build-arg "SOURCE_REVISION=$BUILDKITE_COMMIT" \
    --tag "$ref" "${build_options[@]}" .

  # Read metadata from the host so the scratch runtime needs no shell or coreutils.
  (
    container=$(docker create "$ref")
    trap 'docker rm "$container"' EXIT
    docker cp "$container:/etc/buildkite/byoc-image" "artifacts/$image-marker.txt"
    marker_sha256=$(sha256sum < "artifacts/$image-marker.txt")
    printf '%s  /etc/buildkite/byoc-image\n' "${marker_sha256%% *}" > "artifacts/$image-marker.sha256"
    if [[ "$image" != base ]]; then
      docker cp "$container:/etc/buildkite/agent.sha256" "artifacts/$image-agent.sha256"
      actual=$(docker cp "$container:/usr/bin/buildkite-agent" - | tar -xO | sha256sum)
      test "${actual%% *}" = "$(cut -d ' ' -f1 "artifacts/$image-agent.sha256")"
    fi
  )

  if [[ "$image" == base ]]; then
    docker run --rm --entrypoint bash "$ref" -ec \
      'if command -v buildkite-agent; then exit 1; fi; node --version; git lfs version; aws --version; docker compose version; docker buildx version' \
      > artifacts/base-tools.txt
    continue
  fi

  entrypoint=/bin/start
  if [[ "$image" == runtime-docker ]]; then
    docker run --rm --entrypoint bash "$ref" -ec \
      'for script in /bin/boot /bin/prepare /bin/ready /bin/start; do test -x "$script"; bash -n "$script"; done'
    entrypoint=/usr/bin/buildkite-agent
  fi
  docker run --rm --entrypoint "$entrypoint" "$ref" start --help > "artifacts/$image-docker-executor-help.txt"
  grep -F -- --executor-docker-image "artifacts/$image-docker-executor-help.txt"

  echo "--- Publish $image with short-lived OIDC"
  buildkite-agent oidc request-token \
    --audience "https://$registry" --lifetime 300 \
    | docker login "$registry" --username buildkite --password-stdin
  push_log="artifacts/$image-push.log"
  docker push "$ref" | tee "$push_log"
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
