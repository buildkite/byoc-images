#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")" && pwd)
output=${1:?Usage: warpbuild-runtime/build.sh OUTPUT_DIRECTORY (requires GNU tar)}
mkdir -p "$output"
output=$(cd "$output" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

version=4.9.0
checksum=faaf0084edf08a92a877253620604fbd6ce496d2851a7ae5126dd19f27429e76
bundle="$work/.buildkite-agent"
mkdir -p "$bundle/bin"
archive="$work/agent.tar.gz"
curl --fail --silent --show-error --location \
  "https://github.com/buildkite/agent/releases/download/v$version/buildkite-agent-darwin-arm64-$version.tar.gz" \
  --output "$archive"
echo "$checksum  $archive" | sha256sum --check
tar -xzf "$archive" -C "$bundle/bin" ./buildkite-agent
cp "$root/bin/ready" "$root/bin/start" "$bundle/bin/"
chmod 755 "$bundle/bin/"*
(cd "$bundle" && sha256sum bin/buildkite-agent > agent.sha256)
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --mode=u=rwX,go=rX \
  -C "$work" -cf - .buildkite-agent | gzip -n > "$output/warpbuild-runtime-darwin-arm64.tar.gz"
(cd "$output" && sha256sum warpbuild-runtime-darwin-arm64.tar.gz > SHA256SUMS)
